/// Just Arduino Link - Zero-latency Arduino communication via Dart FFI
///
/// This library provides high-performance serial communication with Arduino
/// using COBS (Consistent Overhead Byte Stuffing) for packet framing.
///
/// Platform support:
/// - Desktop (Windows/macOS/Linux): libserialport for serial I/O
/// - Android: USB via libusb with FD passthrough
/// - iOS: Bluetooth Low Energy via CoreBluetooth
library just_arduino_link;

import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'just_arduino_link_bindings_generated.dart' as bindings;

export 'just_arduino_link_bindings_generated.dart'
    show jal_error_t, cobs_decode_result_t;
export 'src/android_usb.dart' show AndroidUsb, UsbDeviceInfo, UsbOpenResult;
export 'src/arduino_port.dart'
    show
        ArduinoPort,
        DesktopArduinoPort,
        AndroidArduinoPort,
        IosArduinoPort,
        PortConfig,
        PortInfo,
        Parity,
        StopBits,
        FlowControl;
export 'src/ios_ble.dart'
    show
        IosBle,
        BleDeviceInfo,
        BleServiceInfo,
        BleCharacteristicInfo,
        BleCharacteristicValue,
        BleConnectionState,
        BleSerialUUIDs,
        BluetoothState;

/// Error codes returned by native functions.
enum JalError {
  ok(0),
  nullPtr(-1),
  bufferOverflow(-2),
  invalidEncoding(-3),
  portNotFound(-4),
  portOpenFailed(-5),
  portClosed(-6),
  readFailed(-7),
  writeFailed(-8),
  timeout(-9),
  permissionDenied(-10),
  deviceBusy(-11),
  unknown(-100);

  final int code;
  const JalError(this.code);

  static JalError fromCode(int code) {
    return JalError.values.firstWhere(
      (e) => e.code == code,
      orElse: () => JalError.unknown,
    );
  }
}

/// Exception thrown when a native error occurs.
class JalException implements Exception {
  final JalError error;
  final String? message;

  JalException(this.error, [this.message]);

  @override
  String toString() {
    final msg = message != null ? ': $message' : '';
    return 'JalException(${error.name})$msg';
  }
}

/// Initialize the native library.
///
/// Must be called before any other library functions.
/// Safe to call multiple times; subsequent calls are no-ops.
void jalInit() {
  final result = bindings.jal_init();
  if (result != 0) {
    throw JalException(
      JalError.fromCode(result),
      'Failed to initialize library',
    );
  }
}

/// Cleanup library resources.
///
/// Should be called when the library is no longer needed.
void jalCleanup() {
  bindings.jal_cleanup();
}

/// Get the native library version string.
String jalVersion() {
  final ptr = bindings.jal_version();
  return ptr.cast<Utf8>().toDartString();
}

/// COBS (Consistent Overhead Byte Stuffing) encoder/decoder.
///
/// COBS is a packet framing algorithm that eliminates zero bytes from
/// the payload, allowing the zero byte to be used as an unambiguous
/// packet delimiter.
class Cobs {
  Cobs._();

  /// Calculate the maximum encoded size for a given input length.
  static int maxEncodedSize(int inputLen) {
    return bindings.jal_cobs_max_encoded_size(inputLen);
  }

  /// Encode data using COBS algorithm.
  ///
  /// Returns the encoded bytes, or throws [JalException] on error.
  static Uint8List encode(Uint8List input) {
    final maxSize = maxEncodedSize(input.length);
    final inputPtr = malloc<Uint8>(input.length);
    final outputPtr = malloc<Uint8>(maxSize);

    try {
      // Copy input data to native memory
      inputPtr.asTypedList(input.length).setAll(0, input);

      // Perform encoding
      final result = bindings.jal_cobs_encode(
        inputPtr,
        input.length,
        outputPtr,
        maxSize,
      );

      if (result < 0) {
        throw JalException(JalError.fromCode(result), 'COBS encode failed');
      }

      // Copy result to Dart memory
      return Uint8List.fromList(outputPtr.asTypedList(result));
    } finally {
      malloc.free(inputPtr);
      malloc.free(outputPtr);
    }
  }

  /// Decode COBS-encoded data.
  ///
  /// Returns the decoded bytes, or throws [JalException] on error.
  static Uint8List decode(Uint8List encoded) {
    final bufferPtr = malloc<Uint8>(encoded.length);

    try {
      // Copy encoded data to native memory
      bufferPtr.asTypedList(encoded.length).setAll(0, encoded);

      // Perform in-place decoding
      final result = bindings.jal_cobs_decode_inplace(
        bufferPtr,
        encoded.length,
      );

      if (result.error != 0) {
        throw JalException(
          JalError.fromCode(result.error),
          'COBS decode failed',
        );
      }

      // Copy result to Dart memory
      return Uint8List.fromList(bufferPtr.asTypedList(result.decoded_len));
    } finally {
      malloc.free(bufferPtr);
    }
  }
}
