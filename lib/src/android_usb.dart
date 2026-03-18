/// Android USB device access via MethodChannel.
///
/// This module provides Dart bindings to the Android-specific USB APIs
/// exposed via the JustArduinoLinkPlugin Kotlin class.
///
/// Usage flow:
/// 1. Call [AndroidUsb.enumerateDevices] to list available USB devices
/// 2. Call [AndroidUsb.requestPermission] to request user consent
/// 3. Call [AndroidUsb.openDevice] to get the file descriptor
/// 4. Pass the FD to native code via [createPortFromFd]
library;

import 'dart:ffi';
import 'dart:io';

import 'package:flutter/services.dart';

import '../just_arduino_link_bindings_generated.dart' as bindings;

/// Information about a connected USB device.
class UsbDeviceInfo {
  /// Unique device ID for this session.
  final int deviceId;

  /// System device name (e.g., /dev/bus/usb/001/002).
  final String deviceName;

  /// USB Vendor ID.
  final int vendorId;

  /// USB Product ID.
  final int productId;

  /// Manufacturer name from device descriptor.
  final String? manufacturerName;

  /// Product name from device descriptor.
  final String? productName;

  /// Serial number from device descriptor.
  final String? serialNumber;

  /// USB device class.
  final int deviceClass;

  /// USB device subclass.
  final int deviceSubclass;

  /// Number of interfaces.
  final int interfaceCount;

  UsbDeviceInfo({
    required this.deviceId,
    required this.deviceName,
    required this.vendorId,
    required this.productId,
    this.manufacturerName,
    this.productName,
    this.serialNumber,
    this.deviceClass = 0,
    this.deviceSubclass = 0,
    this.interfaceCount = 0,
  });

  factory UsbDeviceInfo.fromMap(Map<dynamic, dynamic> map) {
    return UsbDeviceInfo(
      deviceId: map['deviceId'] as int,
      deviceName: map['deviceName'] as String,
      vendorId: map['vendorId'] as int,
      productId: map['productId'] as int,
      manufacturerName: map['manufacturerName'] as String?,
      productName: map['productName'] as String?,
      serialNumber: map['serialNumber'] as String?,
      deviceClass: map['deviceClass'] as int? ?? 0,
      deviceSubclass: map['deviceSubclass'] as int? ?? 0,
      interfaceCount: map['interfaceCount'] as int? ?? 0,
    );
  }

  /// Returns true if this device has a known Arduino VID.
  bool get isArduino {
    const arduinoVids = {
      0x2341, // Arduino SA
      0x2A03, // Arduino.org
      0x1A86, // CH340 (common Arduino clones)
      0x10C4, // CP210x (Silicon Labs)
      0x0403, // FTDI
      0x067B, // Prolific PL2303
    };
    return arduinoVids.contains(vendorId);
  }

  @override
  String toString() {
    return 'UsbDeviceInfo(deviceId: $deviceId, name: $deviceName, '
        'vid: 0x${vendorId.toRadixString(16)}, '
        'pid: 0x${productId.toRadixString(16)}, '
        'product: $productName)';
  }
}

/// Result of opening a USB device.
class UsbOpenResult {
  /// The file descriptor for the USB device.
  ///
  /// Pass this to [AndroidUsb.createPortFromFd] to create a native port handle.
  final int fileDescriptor;

  /// The device ID.
  final int deviceId;

  /// The device name.
  final String deviceName;

  UsbOpenResult({
    required this.fileDescriptor,
    required this.deviceId,
    required this.deviceName,
  });

  factory UsbOpenResult.fromMap(Map<dynamic, dynamic> map) {
    return UsbOpenResult(
      fileDescriptor: map['fileDescriptor'] as int,
      deviceId: map['deviceId'] as int,
      deviceName: map['deviceName'] as String,
    );
  }
}

/// Android USB device access.
///
/// This class provides platform-channel methods to interact with Android's
/// UsbManager for device enumeration, permission handling, and opening
/// USB devices to obtain file descriptors.
class AndroidUsb {
  static const _channel = MethodChannel('com.justarduino.link/usb');

  AndroidUsb._();

  /// Returns true if running on Android.
  static bool get isSupported => Platform.isAndroid;

  /// Enumerate all connected USB devices.
  ///
  /// Returns a list of [UsbDeviceInfo] for all USB devices currently
  /// connected to the Android device.
  static Future<List<UsbDeviceInfo>> enumerateDevices() async {
    if (!isSupported) {
      throw UnsupportedError('AndroidUsb is only supported on Android');
    }

    final List<dynamic> result = await _channel.invokeMethod(
      'enumerateUsbDevices',
    );
    return result
        .cast<Map<dynamic, dynamic>>()
        .map((map) => UsbDeviceInfo.fromMap(map))
        .toList();
  }

  /// Get only Arduino-compatible devices.
  ///
  /// Filters devices by known Arduino vendor IDs.
  static Future<List<UsbDeviceInfo>> getArduinoDevices() async {
    if (!isSupported) {
      throw UnsupportedError('AndroidUsb is only supported on Android');
    }

    final List<dynamic> result = await _channel.invokeMethod(
      'getArduinoDevices',
    );
    return result
        .cast<Map<dynamic, dynamic>>()
        .map((map) => UsbDeviceInfo.fromMap(map))
        .toList();
  }

  /// Check if we have permission to access a USB device.
  static Future<bool> hasPermission(int deviceId) async {
    if (!isSupported) {
      throw UnsupportedError('AndroidUsb is only supported on Android');
    }

    final bool result = await _channel.invokeMethod('hasPermission', {
      'deviceId': deviceId,
    });
    return result;
  }

  /// Request permission to access a USB device.
  ///
  /// This will show a system dialog asking the user to grant permission.
  /// Returns true if permission was granted, false otherwise.
  static Future<bool> requestPermission(int deviceId) async {
    if (!isSupported) {
      throw UnsupportedError('AndroidUsb is only supported on Android');
    }

    final bool result = await _channel.invokeMethod('requestPermission', {
      'deviceId': deviceId,
    });
    return result;
  }

  /// Open a USB device and get the file descriptor.
  ///
  /// You must have permission before calling this method.
  /// Use [hasPermission] or [requestPermission] first.
  ///
  /// The returned [UsbOpenResult.fileDescriptor] should be passed to
  /// [createPortFromFd] to create a native port handle.
  static Future<UsbOpenResult> openDevice(int deviceId) async {
    if (!isSupported) {
      throw UnsupportedError('AndroidUsb is only supported on Android');
    }

    final Map<dynamic, dynamic> result = await _channel.invokeMethod(
      'openDevice',
      {'deviceId': deviceId},
    );
    return UsbOpenResult.fromMap(result);
  }

  /// Close a previously opened USB device.
  ///
  /// Call this when you're done with the device to release resources.
  static Future<void> closeDevice(int deviceId) async {
    if (!isSupported) return;

    await _channel.invokeMethod('closeDevice', {'deviceId': deviceId});
  }

  /// Create a native port handle from an Android USB file descriptor.
  ///
  /// This calls the native `jal_android_create_from_fd` function which
  /// uses libusb_wrap_sys_device() to wrap the FD for USB I/O.
  ///
  /// Returns a pointer to the port handle, or null if creation failed.
  static Pointer<bindings.jal_port_handle>? createPortFromFd(int fd) {
    if (!isSupported) {
      throw UnsupportedError('AndroidUsb is only supported on Android');
    }

    final handle = bindings.jal_android_create_from_fd(fd);
    if (handle == nullptr) {
      return null;
    }
    return handle;
  }
}
