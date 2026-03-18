/// High-level Arduino communication port abstraction.
///
/// This module provides a unified API for communicating with Arduino
/// devices across all supported platforms:
/// - Desktop (Windows/macOS/Linux): Serial port via native HAL
/// - Android: USB via libusb with FD passthrough
/// - iOS: Bluetooth Low Energy via CoreBluetooth
library;

import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../just_arduino_link_bindings_generated.dart' as bindings;
import 'android_usb.dart';
import 'ios_ble.dart';

/// Serial port configuration.
class PortConfig {
  /// Baud rate (default: 115200).
  final int baudRate;

  /// Data bits per character (default: 8).
  final int dataBits;

  /// Parity mode (default: none).
  final Parity parity;

  /// Stop bits (default: 1).
  final StopBits stopBits;

  /// Flow control mode (default: none).
  final FlowControl flowControl;

  const PortConfig({
    this.baudRate = 115200,
    this.dataBits = 8,
    this.parity = Parity.none,
    this.stopBits = StopBits.one,
    this.flowControl = FlowControl.none,
  });

  /// Default configuration: 115200 8N1.
  static const defaultConfig = PortConfig();

  /// Arduino default: 9600 8N1.
  static const arduino9600 = PortConfig(baudRate: 9600);

  /// Convert to native configuration struct.
  bindings.jal_port_config_t toNative() {
    final config = calloc<bindings.jal_port_config_t>();
    config.ref.baud_rate = baudRate;
    config.ref.data_bits = dataBits;
    config.ref.parity = parity.value;
    config.ref.stop_bits = stopBits.value;
    config.ref.flow_control = flowControl.value;
    return config.ref;
  }
}

/// Parity modes.
enum Parity {
  none(0),
  odd(1),
  even(2),
  mark(3),
  space(4);

  final int value;
  const Parity(this.value);
}

/// Stop bits.
enum StopBits {
  one(1),
  onePointFive(3),
  two(2);

  final int value;
  const StopBits(this.value);
}

/// Flow control modes.
enum FlowControl {
  none(0),
  hardware(1),
  software(2);

  final int value;
  const FlowControl(this.value);
}

/// Port information for discovered ports.
class PortInfo {
  /// Port name/path (e.g., "COM3" or "/dev/ttyUSB0").
  final String name;

  /// Human-readable description.
  final String? description;

  /// Manufacturer name.
  final String? manufacturer;

  /// Serial number.
  final String? serialNumber;

  /// USB Vendor ID.
  final int vendorId;

  /// USB Product ID.
  final int productId;

  PortInfo({
    required this.name,
    this.description,
    this.manufacturer,
    this.serialNumber,
    this.vendorId = 0,
    this.productId = 0,
  });

  /// Returns true if this appears to be an Arduino device.
  bool get isArduino {
    const arduinoVids = {
      0x2341, // Arduino SA
      0x2A03, // Arduino.org
      0x1A86, // CH340 (common clones)
      0x10C4, // CP210x (Silicon Labs)
      0x0403, // FTDI
      0x067B, // Prolific PL2303
    };
    return arduinoVids.contains(vendorId);
  }

  @override
  String toString() {
    return 'PortInfo(name: $name, description: $description, '
        'vid: 0x${vendorId.toRadixString(16)}, pid: 0x${productId.toRadixString(16)})';
  }
}

/// Abstract base class for Arduino communication ports.
///
/// Use [ArduinoPort.enumerate] to discover available ports and
/// [ArduinoPort.open] to connect.
abstract class ArduinoPort {
  /// Stream of received packets (COBS-decoded).
  Stream<Uint8List> get onPacketReceived;

  /// Stream of errors.
  Stream<String> get onError;

  /// Whether the port is currently open.
  bool get isOpen;

  /// Whether async receive is running.
  bool get isAsyncRunning;

  /// Send a packet (will be COBS-encoded).
  Future<void> sendPacket(Uint8List payload);

  /// Receive a packet (blocking with timeout).
  Future<Uint8List> receivePacket({int timeoutMs = 1000});

  /// Start async packet reception.
  void startAsyncReceive();

  /// Stop async packet reception.
  void stopAsyncReceive();

  /// Close the port and release resources.
  Future<void> close();

  /// Enumerate available serial ports (desktop only).
  static Future<List<PortInfo>> enumerate() async {
    if (Platform.isAndroid) {
      // Use Android USB enumeration
      final devices = await AndroidUsb.enumerateDevices();
      return devices
          .map(
            (d) => PortInfo(
              name: d.deviceName,
              description: d.productName,
              manufacturer: d.manufacturerName,
              serialNumber: d.serialNumber,
              vendorId: d.vendorId,
              productId: d.productId,
            ),
          )
          .toList();
    } else if (Platform.isIOS) {
      // iOS uses BLE, no serial enumeration
      return [];
    } else {
      // Desktop: use native enumeration
      return _enumerateDesktopPorts();
    }
  }

  /// Open a serial port by name (desktop only).
  static Future<ArduinoPort> open(
    String portName, {
    PortConfig config = PortConfig.defaultConfig,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      throw UnsupportedError('Use openAndroidUsb() or openIosBle() on mobile');
    }
    return DesktopArduinoPort._open(portName, config);
  }

  /// Open an Android USB device by device ID.
  static Future<ArduinoPort> openAndroidUsb(int deviceId) async {
    if (!Platform.isAndroid) {
      throw UnsupportedError('openAndroidUsb is only supported on Android');
    }
    return AndroidArduinoPort._open(deviceId);
  }

  /// Open an iOS BLE device by device ID.
  static Future<ArduinoPort> openIosBle(
    String deviceId, {
    String serviceUUID = BleSerialUUIDs.nordicUartService,
    String txCharacteristicUUID = BleSerialUUIDs.nordicUartTx,
    String rxCharacteristicUUID = BleSerialUUIDs.nordicUartRx,
  }) async {
    if (!Platform.isIOS) {
      throw UnsupportedError('openIosBle is only supported on iOS');
    }
    return IosArduinoPort._open(
      deviceId,
      serviceUUID: serviceUUID,
      txCharacteristicUUID: txCharacteristicUUID,
      rxCharacteristicUUID: rxCharacteristicUUID,
    );
  }

  static List<PortInfo> _enumerateDesktopPorts() {
    final listPtr = bindings.jal_enumerate_ports();
    if (listPtr == nullptr) return [];

    try {
      final list = listPtr.ref;
      final ports = <PortInfo>[];

      for (var i = 0; i < list.count; i++) {
        final info = list.ports[i];
        ports.add(
          PortInfo(
            name: info.port_name.cast<Utf8>().toDartString(),
            description: info.description != nullptr
                ? info.description.cast<Utf8>().toDartString()
                : null,
            manufacturer: info.manufacturer != nullptr
                ? info.manufacturer.cast<Utf8>().toDartString()
                : null,
            serialNumber: info.serial_number != nullptr
                ? info.serial_number.cast<Utf8>().toDartString()
                : null,
            vendorId: info.vendor_id,
            productId: info.product_id,
          ),
        );
      }

      return ports;
    } finally {
      bindings.jal_free_port_list(listPtr);
    }
  }
}

/// Desktop serial port implementation using native FFI.
class DesktopArduinoPort extends ArduinoPort {
  final Pointer<bindings.jal_port_handle> _handle;
  final _packetController = StreamController<Uint8List>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  ReceivePort? _nativeReceivePort;
  NativeCallable<Void Function(Pointer<Void>, Pointer<Uint8>, Size)>?
  _packetCallback;
  NativeCallable<Void Function(Pointer<Void>, Int32)>? _errorCallback;

  bool _isAsyncRunning = false;

  DesktopArduinoPort._(this._handle);

  static Future<DesktopArduinoPort> _open(
    String portName,
    PortConfig config,
  ) async {
    final namePtr = portName.toNativeUtf8();
    final configPtr = calloc<bindings.jal_port_config_t>();

    try {
      configPtr.ref.baud_rate = config.baudRate;
      configPtr.ref.data_bits = config.dataBits;
      configPtr.ref.parity = config.parity.value;
      configPtr.ref.stop_bits = config.stopBits.value;
      configPtr.ref.flow_control = config.flowControl.value;

      final handle = bindings.jal_open_port(namePtr.cast(), configPtr);
      if (handle == nullptr) {
        throw Exception('Failed to open port: $portName');
      }

      final port = DesktopArduinoPort._(handle);
      await port._setupCallbacks();
      return port;
    } finally {
      calloc.free(namePtr);
      calloc.free(configPtr);
    }
  }

  Future<void> _setupCallbacks() async {
    // Set up native callbacks using NativeCallable
    _packetCallback =
        NativeCallable<
          Void Function(Pointer<Void>, Pointer<Uint8>, Size)
        >.listener(_onPacketReceived);

    _errorCallback =
        NativeCallable<Void Function(Pointer<Void>, Int32)>.listener(_onError);

    // Register callbacks with native code
    bindings.jal_register_packet_callback(
      _handle,
      _packetCallback!.nativeFunction,
      nullptr,
    );

    bindings.jal_register_error_callback(
      _handle,
      _errorCallback!.nativeFunction,
      nullptr,
    );
  }

  void _onPacketReceived(Pointer<Void> ctx, Pointer<Uint8> data, int len) {
    // Copy data to Dart memory before callback returns
    final packet = Uint8List.fromList(data.asTypedList(len));
    _packetController.add(packet);
  }

  void _onError(Pointer<Void> ctx, int errorCode) {
    _errorController.add('Native error: $errorCode');
  }

  @override
  Stream<Uint8List> get onPacketReceived => _packetController.stream;

  @override
  Stream<String> get onError => _errorController.stream;

  @override
  bool get isOpen => bindings.jal_is_port_open(_handle);

  @override
  bool get isAsyncRunning => _isAsyncRunning;

  @override
  Future<void> sendPacket(Uint8List payload) async {
    final dataPtr = calloc<Uint8>(payload.length);
    try {
      dataPtr.asTypedList(payload.length).setAll(0, payload);
      final result = bindings.jal_send_packet(
        _handle,
        dataPtr,
        payload.length,
        1000,
      );
      if (result < 0) {
        throw Exception('Send failed with error: $result');
      }
    } finally {
      calloc.free(dataPtr);
    }
  }

  @override
  Future<Uint8List> receivePacket({int timeoutMs = 1000}) async {
    const maxPacketSize = 256;
    final bufferPtr = calloc<Uint8>(maxPacketSize);
    try {
      final result = bindings.jal_receive_packet(
        _handle,
        bufferPtr,
        maxPacketSize,
        timeoutMs,
      );
      if (result < 0) {
        throw Exception('Receive failed with error: $result');
      }
      return Uint8List.fromList(bufferPtr.asTypedList(result));
    } finally {
      calloc.free(bufferPtr);
    }
  }

  @override
  void startAsyncReceive() {
    if (_isAsyncRunning) return;
    final result = bindings.jal_start_async_receive(_handle);
    if (result == 0) {
      _isAsyncRunning = true;
    }
  }

  @override
  void stopAsyncReceive() {
    if (!_isAsyncRunning) return;
    bindings.jal_stop_async_receive(_handle);
    _isAsyncRunning = false;
  }

  @override
  Future<void> close() async {
    stopAsyncReceive();

    _packetCallback?.close();
    _errorCallback?.close();
    _nativeReceivePort?.close();

    bindings.jal_close_port(_handle);

    await _packetController.close();
    await _errorController.close();
  }
}

/// Android USB port implementation.
class AndroidArduinoPort extends ArduinoPort {
  final int _deviceId;
  Pointer<bindings.jal_port_handle>? _handle;

  final _packetController = StreamController<Uint8List>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  bool _isOpen = false;
  bool _isAsyncRunning = false;

  AndroidArduinoPort._(this._deviceId, this._handle) {
    _isOpen = _handle != null && _handle != nullptr;
  }

  static Future<AndroidArduinoPort> _open(int deviceId) async {
    // Request permission if needed
    if (!await AndroidUsb.hasPermission(deviceId)) {
      final granted = await AndroidUsb.requestPermission(deviceId);
      if (!granted) {
        throw Exception('USB permission denied');
      }
    }

    // Open device and get FD
    final result = await AndroidUsb.openDevice(deviceId);
    final fd = result.fileDescriptor;

    // Create native port from FD
    final handle = bindings.jal_android_create_from_fd(fd);
    if (handle == nullptr) {
      await AndroidUsb.closeDevice(deviceId);
      throw Exception('Failed to create port from USB FD');
    }

    return AndroidArduinoPort._(deviceId, handle);
  }

  @override
  Stream<Uint8List> get onPacketReceived => _packetController.stream;

  @override
  Stream<String> get onError => _errorController.stream;

  @override
  bool get isOpen => _isOpen && _handle != null && _handle != nullptr;

  @override
  bool get isAsyncRunning => _isAsyncRunning;

  @override
  Future<void> sendPacket(Uint8List payload) async {
    if (!isOpen) throw Exception('Port not open');

    final dataPtr = calloc<Uint8>(payload.length);
    try {
      dataPtr.asTypedList(payload.length).setAll(0, payload);
      final result = bindings.jal_send_packet(
        _handle!,
        dataPtr,
        payload.length,
        1000,
      );
      if (result < 0) {
        throw Exception('Send failed with error: $result');
      }
    } finally {
      calloc.free(dataPtr);
    }
  }

  @override
  Future<Uint8List> receivePacket({int timeoutMs = 1000}) async {
    if (!isOpen) throw Exception('Port not open');

    const maxPacketSize = 256;
    final bufferPtr = calloc<Uint8>(maxPacketSize);
    try {
      final result = bindings.jal_receive_packet(
        _handle!,
        bufferPtr,
        maxPacketSize,
        timeoutMs,
      );
      if (result < 0) {
        throw Exception('Receive failed with error: $result');
      }
      return Uint8List.fromList(bufferPtr.asTypedList(result));
    } finally {
      calloc.free(bufferPtr);
    }
  }

  @override
  void startAsyncReceive() {
    if (!isOpen || _isAsyncRunning) return;
    final result = bindings.jal_start_async_receive(_handle!);
    if (result == 0) {
      _isAsyncRunning = true;
    }
  }

  @override
  void stopAsyncReceive() {
    if (!_isAsyncRunning || !isOpen) return;
    bindings.jal_stop_async_receive(_handle!);
    _isAsyncRunning = false;
  }

  @override
  Future<void> close() async {
    stopAsyncReceive();

    if (_handle != null && _handle != nullptr) {
      bindings.jal_close_port(_handle!);
    }

    await AndroidUsb.closeDevice(_deviceId);

    _isOpen = false;
    _handle = null;

    await _packetController.close();
    await _errorController.close();
  }
}

/// iOS BLE port implementation.
class IosArduinoPort extends ArduinoPort {
  final String _deviceId;
  final String _serviceUUID;
  final String _txCharacteristicUUID;
  final String _rxCharacteristicUUID;

  final _packetController = StreamController<Uint8List>.broadcast();
  final _errorController = StreamController<String>.broadcast();

  StreamSubscription<BleCharacteristicValue>? _notificationSubscription;
  StreamSubscription<BleConnectionState>? _connectionSubscription;

  // COBS receive buffer
  final _rxBuffer = <int>[];
  bool _isOpen = false;
  bool _isAsyncRunning = false;

  IosArduinoPort._(
    this._deviceId,
    this._serviceUUID,
    this._txCharacteristicUUID,
    this._rxCharacteristicUUID,
  );

  static Future<IosArduinoPort> _open(
    String deviceId, {
    required String serviceUUID,
    required String txCharacteristicUUID,
    required String rxCharacteristicUUID,
  }) async {
    IosBle.initialize();

    // Connect to device
    await IosBle.connect(deviceId);

    // Discover services
    final services = await IosBle.discoverServices(deviceId);
    final hasService = services.any(
      (s) => s.uuid.toUpperCase() == serviceUUID.toUpperCase(),
    );
    if (!hasService) {
      await IosBle.disconnect(deviceId);
      throw Exception('Service $serviceUUID not found on device');
    }

    // Enable notifications on TX characteristic
    await IosBle.setNotify(
      deviceId: deviceId,
      serviceUUID: serviceUUID,
      characteristicUUID: txCharacteristicUUID,
      enable: true,
    );

    final port = IosArduinoPort._(
      deviceId,
      serviceUUID,
      txCharacteristicUUID,
      rxCharacteristicUUID,
    );
    port._isOpen = true;
    port._setupListeners();
    return port;
  }

  void _setupListeners() {
    // Listen for characteristic notifications
    _notificationSubscription = IosBle.onCharacteristicChanged.listen((value) {
      if (value.deviceId == _deviceId &&
          value.characteristicUUID.toUpperCase() ==
              _txCharacteristicUUID.toUpperCase()) {
        _processReceivedData(value.data);
      }
    });

    // Listen for disconnection
    _connectionSubscription = IosBle.onConnectionStateChanged.listen((state) {
      if (state.deviceId == _deviceId && !state.isConnected) {
        _isOpen = false;
        if (state.error != null) {
          _errorController.add('Disconnected: ${state.error}');
        }
      }
    });
  }

  void _processReceivedData(Uint8List data) {
    // Process incoming COBS-encoded data
    for (final byte in data) {
      if (byte == 0x00) {
        // End of packet
        if (_rxBuffer.isNotEmpty) {
          final encoded = Uint8List.fromList(_rxBuffer);
          _rxBuffer.clear();

          // Decode COBS
          try {
            final decoded = _cobsDecode(encoded);
            _packetController.add(decoded);
          } catch (e) {
            _errorController.add('COBS decode error: $e');
          }
        }
      } else {
        _rxBuffer.add(byte);
      }
    }
  }

  Uint8List _cobsDecode(Uint8List encoded) {
    // Use native COBS decoder
    final bufferPtr = calloc<Uint8>(encoded.length);
    try {
      bufferPtr.asTypedList(encoded.length).setAll(0, encoded);
      final result = bindings.jal_cobs_decode_inplace(
        bufferPtr,
        encoded.length,
      );
      if (result.error != 0) {
        throw Exception('COBS decode error: ${result.error}');
      }
      return Uint8List.fromList(bufferPtr.asTypedList(result.decoded_len));
    } finally {
      calloc.free(bufferPtr);
    }
  }

  @override
  Stream<Uint8List> get onPacketReceived => _packetController.stream;

  @override
  Stream<String> get onError => _errorController.stream;

  @override
  bool get isOpen => _isOpen;

  @override
  bool get isAsyncRunning => _isAsyncRunning;

  @override
  Future<void> sendPacket(Uint8List payload) async {
    if (!_isOpen) throw Exception('Port not open');

    // Encode with COBS
    final encoded = _cobsEncode(payload);

    // Add frame delimiter
    final frame = Uint8List(encoded.length + 1);
    frame.setRange(0, encoded.length, encoded);
    frame[encoded.length] = 0x00;

    // Send via BLE
    await IosBle.write(
      deviceId: _deviceId,
      serviceUUID: _serviceUUID,
      characteristicUUID: _rxCharacteristicUUID, // Write to RX characteristic
      data: frame,
      withResponse: false, // Use write without response for speed
    );
  }

  Uint8List _cobsEncode(Uint8List payload) {
    final maxSize = bindings.jal_cobs_max_encoded_size(payload.length);
    final inputPtr = calloc<Uint8>(payload.length);
    final outputPtr = calloc<Uint8>(maxSize);

    try {
      inputPtr.asTypedList(payload.length).setAll(0, payload);
      final result = bindings.jal_cobs_encode(
        inputPtr,
        payload.length,
        outputPtr,
        maxSize,
      );
      if (result < 0) {
        throw Exception('COBS encode error: $result');
      }
      return Uint8List.fromList(outputPtr.asTypedList(result));
    } finally {
      calloc.free(inputPtr);
      calloc.free(outputPtr);
    }
  }

  @override
  Future<Uint8List> receivePacket({int timeoutMs = 1000}) async {
    // For BLE, use async stream-based reception
    return await _packetController.stream.first.timeout(
      Duration(milliseconds: timeoutMs),
      onTimeout: () => throw TimeoutException('Receive timeout'),
    );
  }

  @override
  void startAsyncReceive() {
    // BLE is always async via notifications
    _isAsyncRunning = true;
  }

  @override
  void stopAsyncReceive() {
    _isAsyncRunning = false;
  }

  @override
  Future<void> close() async {
    _isAsyncRunning = false;

    await _notificationSubscription?.cancel();
    await _connectionSubscription?.cancel();

    // Disable notifications
    try {
      await IosBle.setNotify(
        deviceId: _deviceId,
        serviceUUID: _serviceUUID,
        characteristicUUID: _txCharacteristicUUID,
        enable: false,
      );
    } catch (_) {}

    await IosBle.disconnect(_deviceId);

    _isOpen = false;

    await _packetController.close();
    await _errorController.close();
  }
}
