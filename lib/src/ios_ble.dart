/// iOS BLE device access via MethodChannel.
///
/// This module provides Dart bindings to the iOS-specific CoreBluetooth APIs
/// exposed via the JustArduinoLinkPlugin Swift class.
///
/// Usage flow:
/// 1. Call [IosBle.getBluetoothState] to check BLE availability
/// 2. Call [IosBle.startScan] to discover nearby BLE devices
/// 3. Call [IosBle.connect] to connect to a device
/// 4. Call [IosBle.discoverServices] to find available services
/// 5. Call [IosBle.setNotify] to enable notifications on RX characteristic
/// 6. Call [IosBle.write] to send data via TX characteristic
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';

/// Information about a discovered BLE device.
class BleDeviceInfo {
  /// Unique device identifier (UUID on iOS).
  final String deviceId;

  /// Device name from advertisement or GATT.
  final String name;

  /// Signal strength in dBm.
  final int rssi;

  /// Manufacturer-specific advertisement data.
  final Uint8List? manufacturerData;

  /// Advertised service UUIDs.
  final List<String> serviceUUIDs;

  /// Whether the device is connectable.
  final bool isConnectable;

  BleDeviceInfo({
    required this.deviceId,
    required this.name,
    required this.rssi,
    this.manufacturerData,
    this.serviceUUIDs = const [],
    this.isConnectable = true,
  });

  factory BleDeviceInfo.fromMap(Map<dynamic, dynamic> map) {
    return BleDeviceInfo(
      deviceId: map['deviceId'] as String,
      name: map['name'] as String? ?? 'Unknown',
      rssi: map['rssi'] as int? ?? -100,
      manufacturerData: map['manufacturerData'] != null
          ? Uint8List.fromList((map['manufacturerData'] as List).cast<int>())
          : null,
      serviceUUIDs: (map['serviceUUIDs'] as List?)?.cast<String>() ?? [],
      isConnectable: map['isConnectable'] as bool? ?? true,
    );
  }

  @override
  String toString() {
    return 'BleDeviceInfo(deviceId: $deviceId, name: $name, rssi: $rssi)';
  }
}

/// Information about a BLE service.
class BleServiceInfo {
  /// Service UUID.
  final String uuid;

  /// Whether this is a primary service.
  final bool isPrimary;

  /// Characteristics in this service.
  final List<BleCharacteristicInfo> characteristics;

  BleServiceInfo({
    required this.uuid,
    this.isPrimary = true,
    this.characteristics = const [],
  });

  factory BleServiceInfo.fromMap(Map<dynamic, dynamic> map) {
    return BleServiceInfo(
      uuid: map['uuid'] as String,
      isPrimary: map['isPrimary'] as bool? ?? true,
      characteristics:
          (map['characteristics'] as List?)
              ?.map((c) => BleCharacteristicInfo.fromMap(c as Map))
              .toList() ??
          [],
    );
  }
}

/// Information about a BLE characteristic.
class BleCharacteristicInfo {
  /// Characteristic UUID.
  final String uuid;

  /// Supported properties.
  final List<String> properties;

  BleCharacteristicInfo({required this.uuid, this.properties = const []});

  factory BleCharacteristicInfo.fromMap(Map<dynamic, dynamic> map) {
    return BleCharacteristicInfo(
      uuid: map['uuid'] as String,
      properties: (map['properties'] as List?)?.cast<String>() ?? [],
    );
  }

  bool get canRead => properties.contains('read');
  bool get canWrite =>
      properties.contains('write') ||
      properties.contains('writeWithoutResponse');
  bool get canNotify =>
      properties.contains('notify') || properties.contains('indicate');
}

/// Bluetooth state.
enum BluetoothState { unknown, resetting, unsupported, unauthorized, off, on }

/// iOS BLE (CoreBluetooth) access.
///
/// This class provides platform-channel methods to interact with iOS's
/// CoreBluetooth framework for BLE device discovery, connection, and
/// data transfer.
class IosBle {
  static const _channel = MethodChannel('com.justarduino.link/ble');

  /// Stream controller for device discovery events.
  static final _deviceDiscoveredController =
      StreamController<BleDeviceInfo>.broadcast();

  /// Stream controller for characteristic value changes (notifications).
  static final _characteristicChangedController =
      StreamController<BleCharacteristicValue>.broadcast();

  /// Stream controller for connection state changes.
  static final _connectionStateController =
      StreamController<BleConnectionState>.broadcast();

  /// Stream controller for Bluetooth state changes.
  static final _bluetoothStateController =
      StreamController<BluetoothState>.broadcast();

  static bool _initialized = false;

  IosBle._();

  /// Returns true if running on iOS.
  static bool get isSupported => Platform.isIOS;

  /// Initialize the BLE event handler.
  ///
  /// Must be called before using any BLE methods.
  static void initialize() {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onDeviceDiscovered':
          final map = call.arguments as Map<dynamic, dynamic>;
          _deviceDiscoveredController.add(BleDeviceInfo.fromMap(map));
          break;

        case 'onCharacteristicChanged':
          final map = call.arguments as Map<dynamic, dynamic>;
          _characteristicChangedController.add(
            BleCharacteristicValue(
              deviceId: map['deviceId'] as String,
              serviceUUID: map['serviceUUID'] as String,
              characteristicUUID: map['characteristicUUID'] as String,
              data: (map['data'] as Uint8List?) ?? Uint8List(0),
            ),
          );
          break;

        case 'onDeviceConnected':
          final map = call.arguments as Map<dynamic, dynamic>;
          _connectionStateController.add(
            BleConnectionState(
              deviceId: map['deviceId'] as String,
              isConnected: true,
            ),
          );
          break;

        case 'onDeviceDisconnected':
          final map = call.arguments as Map<dynamic, dynamic>;
          _connectionStateController.add(
            BleConnectionState(
              deviceId: map['deviceId'] as String,
              isConnected: false,
              error: map['error'] as String?,
            ),
          );
          break;

        case 'onBluetoothStateChanged':
          final map = call.arguments as Map<dynamic, dynamic>;
          final state = _parseBluetoothState(map['state'] as String);
          _bluetoothStateController.add(state);
          break;
      }
    });
  }

  /// Stream of discovered devices during scanning.
  static Stream<BleDeviceInfo> get onDeviceDiscovered =>
      _deviceDiscoveredController.stream;

  /// Stream of characteristic value changes (notifications).
  static Stream<BleCharacteristicValue> get onCharacteristicChanged =>
      _characteristicChangedController.stream;

  /// Stream of connection state changes.
  static Stream<BleConnectionState> get onConnectionStateChanged =>
      _connectionStateController.stream;

  /// Stream of Bluetooth state changes.
  static Stream<BluetoothState> get onBluetoothStateChanged =>
      _bluetoothStateController.stream;

  // MARK: - Scanning

  /// Start scanning for BLE devices.
  ///
  /// [serviceUUIDs] - Optional list of service UUIDs to filter by.
  /// [timeoutMs] - Scan timeout in milliseconds (default: 10000).
  static Future<void> startScan({
    List<String>? serviceUUIDs,
    int timeoutMs = 10000,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('IosBle is only supported on iOS');
    }

    await _channel.invokeMethod('startScan', {
      'serviceUUIDs': serviceUUIDs,
      'timeoutMs': timeoutMs,
    });
  }

  /// Stop scanning for BLE devices.
  static Future<void> stopScan() async {
    if (!isSupported) return;
    await _channel.invokeMethod('stopScan');
  }

  /// Check if currently scanning.
  static Future<bool> isScanning() async {
    if (!isSupported) return false;
    return await _channel.invokeMethod('isScanning') as bool;
  }

  /// Get list of discovered devices.
  static Future<List<BleDeviceInfo>> getDiscoveredDevices() async {
    if (!isSupported) return [];
    final List<dynamic> result = await _channel.invokeMethod(
      'getDiscoveredDevices',
    );
    return result
        .cast<Map<dynamic, dynamic>>()
        .map((map) => BleDeviceInfo.fromMap(map))
        .toList();
  }

  // MARK: - Connection

  /// Connect to a BLE device.
  ///
  /// Returns device info on successful connection.
  static Future<BleDeviceInfo> connect(
    String deviceId, {
    int timeoutMs = 30000,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('IosBle is only supported on iOS');
    }

    final result = await _channel.invokeMethod('connect', {
      'deviceId': deviceId,
      'timeoutMs': timeoutMs,
    });
    return BleDeviceInfo.fromMap(result as Map<dynamic, dynamic>);
  }

  /// Disconnect from a BLE device.
  static Future<void> disconnect(String deviceId) async {
    if (!isSupported) return;
    await _channel.invokeMethod('disconnect', {'deviceId': deviceId});
  }

  /// Check if a device is connected.
  static Future<bool> isConnected(String deviceId) async {
    if (!isSupported) return false;
    return await _channel.invokeMethod('isConnected', {'deviceId': deviceId})
        as bool;
  }

  /// Get list of currently connected devices.
  static Future<List<BleDeviceInfo>> getConnectedDevices() async {
    if (!isSupported) return [];
    final List<dynamic> result = await _channel.invokeMethod(
      'getConnectedDevices',
    );
    return result
        .cast<Map<dynamic, dynamic>>()
        .map((map) => BleDeviceInfo.fromMap(map))
        .toList();
  }

  // MARK: - Services & Characteristics

  /// Discover services and characteristics for a connected device.
  static Future<List<BleServiceInfo>> discoverServices(String deviceId) async {
    if (!isSupported) {
      throw UnsupportedError('IosBle is only supported on iOS');
    }

    final List<dynamic> result = await _channel.invokeMethod(
      'discoverServices',
      {'deviceId': deviceId},
    );
    return result
        .cast<Map<dynamic, dynamic>>()
        .map((map) => BleServiceInfo.fromMap(map))
        .toList();
  }

  /// Enable or disable notifications for a characteristic.
  static Future<bool> setNotify({
    required String deviceId,
    required String serviceUUID,
    required String characteristicUUID,
    bool enable = true,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('IosBle is only supported on iOS');
    }

    return await _channel.invokeMethod('setNotifyCharacteristic', {
          'deviceId': deviceId,
          'serviceUUID': serviceUUID,
          'characteristicUUID': characteristicUUID,
          'enable': enable,
        })
        as bool;
  }

  // MARK: - Read/Write

  /// Write data to a characteristic.
  ///
  /// [withResponse] - If true, wait for write confirmation.
  static Future<void> write({
    required String deviceId,
    required String serviceUUID,
    required String characteristicUUID,
    required Uint8List data,
    bool withResponse = true,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('IosBle is only supported on iOS');
    }

    await _channel.invokeMethod('writeCharacteristic', {
      'deviceId': deviceId,
      'serviceUUID': serviceUUID,
      'characteristicUUID': characteristicUUID,
      'data': data,
      'withResponse': withResponse,
    });
  }

  /// Read data from a characteristic.
  static Future<Uint8List> read({
    required String deviceId,
    required String serviceUUID,
    required String characteristicUUID,
  }) async {
    if (!isSupported) {
      throw UnsupportedError('IosBle is only supported on iOS');
    }

    final result = await _channel.invokeMethod('readCharacteristic', {
      'deviceId': deviceId,
      'serviceUUID': serviceUUID,
      'characteristicUUID': characteristicUUID,
    });
    return result as Uint8List;
  }

  // MARK: - State

  /// Get current Bluetooth state.
  static Future<BluetoothState> getBluetoothState() async {
    if (!isSupported) return BluetoothState.unsupported;
    final state = await _channel.invokeMethod('getBluetoothState') as String;
    return _parseBluetoothState(state);
  }

  /// Request MTU size for a device.
  ///
  /// Note: iOS automatically negotiates the maximum MTU.
  /// This returns the current negotiated MTU.
  static Future<int> requestMtu(String deviceId, {int mtu = 512}) async {
    if (!isSupported) return 20;
    return await _channel.invokeMethod('requestMtu', {
          'deviceId': deviceId,
          'mtu': mtu,
        })
        as int;
  }

  static BluetoothState _parseBluetoothState(String state) {
    switch (state) {
      case 'on':
        return BluetoothState.on;
      case 'off':
        return BluetoothState.off;
      case 'unauthorized':
        return BluetoothState.unauthorized;
      case 'unsupported':
        return BluetoothState.unsupported;
      case 'resetting':
        return BluetoothState.resetting;
      default:
        return BluetoothState.unknown;
    }
  }

  /// Dispose of the BLE manager.
  static void dispose() {
    _deviceDiscoveredController.close();
    _characteristicChangedController.close();
    _connectionStateController.close();
    _bluetoothStateController.close();
    _initialized = false;
  }
}

/// Value received from a BLE characteristic notification.
class BleCharacteristicValue {
  final String deviceId;
  final String serviceUUID;
  final String characteristicUUID;
  final Uint8List data;

  BleCharacteristicValue({
    required this.deviceId,
    required this.serviceUUID,
    required this.characteristicUUID,
    required this.data,
  });
}

/// BLE connection state change event.
class BleConnectionState {
  final String deviceId;
  final bool isConnected;
  final String? error;

  BleConnectionState({
    required this.deviceId,
    required this.isConnected,
    this.error,
  });
}

/// Common BLE Serial Service UUIDs.
///
/// These UUIDs are commonly used by Arduino BLE serial modules.
class BleSerialUUIDs {
  BleSerialUUIDs._();

  // Nordic UART Service (NUS)
  static const nordicUartService = '6E400001-B5A3-F393-E0A9-E50E24DCCA9E';
  static const nordicUartRx =
      '6E400002-B5A3-F393-E0A9-E50E24DCCA9E'; // Write to this
  static const nordicUartTx =
      '6E400003-B5A3-F393-E0A9-E50E24DCCA9E'; // Notify from this

  // HM-10/HM-16 Transparent Serial
  static const hm10Service = '0000FFE0-0000-1000-8000-00805F9B34FB';
  static const hm10Characteristic =
      '0000FFE1-0000-1000-8000-00805F9B34FB'; // Read/Write/Notify
}
