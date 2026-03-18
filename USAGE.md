# Just Arduino Link - Usage Guide

This guide provides detailed instructions for using Just Arduino Link across all supported platforms.

## Table of Contents

- [Installation](#installation)
- [Initialization](#initialization)
- [COBS Encoding/Decoding](#cobs-encodingdecoding)
- [Desktop Serial Communication](#desktop-serial-communication)
- [Android USB Communication](#android-usb-communication)
- [iOS Bluetooth Low Energy](#ios-bluetooth-low-energy)
- [Cross-Platform Patterns](#cross-platform-patterns)
- [Error Handling](#error-handling)
- [Best Practices](#best-practices)

---

## Installation

Add the dependency to your `pubspec.yaml`:

```yaml
dependencies:
  just_arduino_link:
    path: packages/just_arduino_link
```

Run `flutter pub get` to install.

---

## Initialization

The library must be initialized before use and cleaned up when done.

```dart
import 'package:just_arduino_link/just_arduino_link.dart';

void main() {
  // Initialize native library (required, call once at app start)
  jalInit();

  // Get library version
  print('Library version: ${jalVersion()}');

  // ... your application code ...

  // Cleanup when done (call once at app shutdown)
  jalCleanup();
}
```

### Flutter Integration

For Flutter apps, initialize in your main entry point:

```dart
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  jalInit();
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key});

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  @override
  void dispose() {
    jalCleanup();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: HomeScreen(),
    );
  }
}
```

---

## COBS Encoding/Decoding

COBS (Consistent Overhead Byte Stuffing) eliminates zero bytes from payloads, allowing `0x00` to serve as an unambiguous packet delimiter.

### When to Use COBS

- Serial communication with byte-stream protocols
- Packet framing without length prefixes
- Low-overhead data encoding (max ~0.4% overhead)

### Basic Encoding/Decoding

```dart
import 'dart:typed_data';
import 'package:just_arduino_link/just_arduino_link.dart';

void cobsExample() {
  // Original data with zero bytes
  final original = Uint8List.fromList([0x01, 0x02, 0x00, 0x03, 0x00, 0x04]);

  // Encode (no zero bytes in output)
  final encoded = Cobs.encode(original);
  print('Encoded: ${encoded.map((b) => '0x${b.toRadixString(16).padLeft(2, '0')}').join(', ')}');
  // Output: Encoded: 0x03, 0x01, 0x02, 0x02, 0x03, 0x02, 0x04

  // Decode back to original
  final decoded = Cobs.decode(encoded);
  print('Decoded matches: ${_listEquals(original, decoded)}');
}

bool _listEquals(Uint8List a, Uint8List b) {
  if (a.length != b.length) return false;
  for (int i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
```

### Buffer Size Calculation

```dart
// Calculate maximum encoded size before encoding
final inputLength = 100;
final maxEncodedSize = Cobs.maxEncodedSize(inputLength);
print('Max encoded size for $inputLength bytes: $maxEncodedSize');
// Max encoded size for 100 bytes: 101 (adds ~1% overhead)
```

### Packet Framing Pattern

```dart
/// Send a framed packet
Future<void> sendFramedPacket(ArduinoPort port, Uint8List payload) async {
  // Encode with COBS
  final encoded = Cobs.encode(payload);

  // Send encoded data followed by delimiter
  final packet = Uint8List(encoded.length + 1);
  packet.setAll(0, encoded);
  packet[encoded.length] = 0x00; // Packet delimiter

  await port.sendPacket(packet);
}

/// Receive and decode a framed packet
Future<Uint8List> receiveFramedPacket(ArduinoPort port) async {
  final buffer = <int>[];

  while (true) {
    final byte = await port.readByte();
    if (byte == 0x00) {
      // End of packet, decode
      return Cobs.decode(Uint8List.fromList(buffer));
    }
    buffer.add(byte);
  }
}
```

---

## Desktop Serial Communication

On Windows, macOS, and Linux, communicate via native serial ports.

### Port Discovery

```dart
import 'package:just_arduino_link/just_arduino_link.dart';

Future<void> discoverPorts() async {
  final ports = await ArduinoPort.enumerate();

  for (final port in ports) {
    print('Port: ${port.name}');
    print('  Description: ${port.description}');
    print('  Manufacturer: ${port.manufacturer}');
    print('  VID: 0x${port.vendorId.toRadixString(16)}');
    print('  PID: 0x${port.productId.toRadixString(16)}');
    print('  Is Arduino: ${port.isArduino}');
    print('');
  }
}
```

### Opening a Port

```dart
Future<void> openPort() async {
  // Open with default settings (115200 8N1)
  final port = await ArduinoPort.open('/dev/ttyUSB0');

  // Or with custom configuration
  final portCustom = await ArduinoPort.open(
    'COM3',
    config: PortConfig(
      baudRate: 9600,
      dataBits: 8,
      parity: Parity.none,
      stopBits: StopBits.one,
      flowControl: FlowControl.none,
    ),
  );
}
```

### Reading and Writing

```dart
Future<void> communicateWithArduino() async {
  final port = await ArduinoPort.open('/dev/ttyUSB0');

  try {
    // Send a command
    await port.sendPacket(Uint8List.fromList([0x01, 0x02, 0x03]));

    // Receive response (blocking with timeout)
    final response = await port.receivePacket(timeoutMs: 2000);
    print('Received: $response');

  } finally {
    await port.close();
  }
}
```

### Async Receive with Streams

```dart
Future<void> asyncReceive() async {
  final port = await ArduinoPort.open('/dev/ttyUSB0');

  // Listen for incoming packets
  port.onPacketReceived.listen((packet) {
    print('Received packet: $packet');
  });

  // Listen for errors
  port.onError.listen((error) {
    print('Error: $error');
  });

  // Start async receive
  port.startAsyncReceive();

  // ... do other work ...

  // Stop when done
  port.stopAsyncReceive();
  await port.close();
}
```

### Port Configuration Options

| Option | Values | Default |
|--------|--------|---------|
| `baudRate` | 300 - 3000000 | 115200 |
| `dataBits` | 5, 6, 7, 8 | 8 |
| `parity` | `none`, `odd`, `even`, `mark`, `space` | `none` |
| `stopBits` | `one`, `onePointFive`, `two` | `one` |
| `flowControl` | `none`, `hardware`, `software` | `none` |

### Common Baud Rates

```dart
// Predefined configurations
PortConfig.defaultConfig; // 115200 8N1
PortConfig.arduino9600;   // 9600 8N1

// Custom high-speed
PortConfig(baudRate: 921600);
```

---

## Android USB Communication

On Android, access Arduino devices via USB OTG.

### Prerequisites

1. Android device with USB OTG support
2. OTG adapter or USB-C port
3. App must declare USB permission in `AndroidManifest.xml`:

```xml
<manifest>
  <uses-feature android:name="android.hardware.usb.host" />

  <application>
    <activity>
      <intent-filter>
        <action android:name="android.hardware.usb.action.USB_DEVICE_ATTACHED" />
      </intent-filter>
      <meta-data
        android:name="android.hardware.usb.action.USB_DEVICE_ATTACHED"
        android:resource="@xml/device_filter" />
    </activity>
  </application>
</manifest>
```

### Device Discovery

```dart
import 'package:just_arduino_link/just_arduino_link.dart';

Future<void> discoverUsbDevices() async {
  // Get all USB devices
  final devices = await AndroidUsb.enumerateDevices();

  // Or filter to Arduino-compatible devices only
  final arduinoDevices = await AndroidUsb.getArduinoDevices();

  for (final device in arduinoDevices) {
    print('Device: ${device.productName}');
    print('  Device ID: ${device.deviceId}');
    print('  VID: 0x${device.vendorId.toRadixString(16)}');
    print('  PID: 0x${device.productId.toRadixString(16)}');
    print('  Is Arduino: ${device.isArduino}');
  }
}
```

### Permission Handling

```dart
Future<void> requestUsbPermission(UsbDeviceInfo device) async {
  // Check existing permission
  final hasPermission = await AndroidUsb.hasPermission(device.deviceId);

  if (!hasPermission) {
    // Request permission (shows system dialog)
    final granted = await AndroidUsb.requestPermission(device.deviceId);

    if (!granted) {
      throw Exception('USB permission denied');
    }
  }
}
```

### Opening USB Device

```dart
Future<void> openUsbDevice() async {
  final devices = await AndroidUsb.getArduinoDevices();
  if (devices.isEmpty) {
    throw Exception('No Arduino devices found');
  }

  final device = devices.first;

  // Request permission
  await AndroidUsb.requestPermission(device.deviceId);

  // Open device
  final port = await ArduinoPort.openAndroidUsb(device.deviceId);

  try {
    // Send data
    await port.sendPacket(Uint8List.fromList([0x01, 0x02]));

    // Receive response
    final response = await port.receivePacket(timeoutMs: 1000);
    print('Response: $response');
  } finally {
    await port.close();
  }
}
```

### Complete Android Example

```dart
class AndroidArduinoService {
  ArduinoPort? _port;

  Future<List<UsbDeviceInfo>> scanDevices() async {
    if (!AndroidUsb.isSupported) return [];
    return AndroidUsb.getArduinoDevices();
  }

  Future<void> connect(UsbDeviceInfo device) async {
    // Request permission
    final granted = await AndroidUsb.requestPermission(device.deviceId);
    if (!granted) throw Exception('Permission denied');

    // Open port
    _port = await ArduinoPort.openAndroidUsb(device.deviceId);

    // Setup async receive
    _port!.onPacketReceived.listen(_handlePacket);
    _port!.onError.listen(_handleError);
    _port!.startAsyncReceive();
  }

  Future<void> send(Uint8List data) async {
    await _port?.sendPacket(data);
  }

  void _handlePacket(Uint8List packet) {
    print('Received: $packet');
  }

  void _handleError(String error) {
    print('Error: $error');
  }

  Future<void> disconnect() async {
    _port?.stopAsyncReceive();
    await _port?.close();
    _port = null;
  }
}
```

---

## iOS Bluetooth Low Energy

On iOS, communicate with Arduino via BLE (Bluetooth Low Energy).

### Prerequisites

1. Arduino with BLE capability (e.g., Arduino Nano 33 BLE, ESP32)
2. BLE serial service (Nordic UART Service recommended)
3. iOS app permissions in `Info.plist`:

```xml
<key>NSBluetoothAlwaysUsageDescription</key>
<string>This app uses Bluetooth to communicate with Arduino devices.</string>
<key>NSBluetoothPeripheralUsageDescription</key>
<string>This app uses Bluetooth to communicate with Arduino devices.</string>
<key>UIBackgroundModes</key>
<array>
  <string>bluetooth-central</string>
</array>
```

### Initialization

```dart
import 'package:just_arduino_link/just_arduino_link.dart';

void initBle() {
  // Initialize BLE event handler (call once)
  IosBle.initialize();

  // Listen for Bluetooth state changes
  IosBle.onBluetoothStateChanged.listen((state) {
    print('Bluetooth state: $state');
  });
}
```

### Device Discovery

```dart
Future<void> scanForDevices() async {
  // Check Bluetooth is available
  final state = await IosBle.getBluetoothState();
  if (state != BluetoothState.on) {
    throw Exception('Bluetooth is not available: $state');
  }

  // Listen for discovered devices
  IosBle.onDeviceDiscovered.listen((device) {
    print('Found: ${device.name} (${device.deviceId})');
    print('  RSSI: ${device.rssi} dBm');
    print('  Services: ${device.serviceUUIDs}');
  });

  // Start scanning (optionally filter by service UUID)
  await IosBle.startScan(
    serviceUUIDs: [BleSerialUUIDs.nordicUartService],
    timeoutMs: 10000,
  );

  // Wait for scan
  await Future.delayed(Duration(seconds: 10));

  // Stop scanning
  await IosBle.stopScan();

  // Get all discovered devices
  final devices = await IosBle.getDiscoveredDevices();
  print('Found ${devices.length} devices');
}
```

### Connecting to Device

```dart
Future<void> connectToDevice(String deviceId) async {
  // Listen for connection state changes
  IosBle.onConnectionStateChanged.listen((state) {
    if (state.isConnected) {
      print('Connected to ${state.deviceId}');
    } else {
      print('Disconnected from ${state.deviceId}: ${state.error}');
    }
  });

  // Connect with timeout
  final device = await IosBle.connect(deviceId, timeoutMs: 30000);
  print('Connected: ${device.name}');

  // Discover services
  final services = await IosBle.discoverServices(deviceId);
  for (final service in services) {
    print('Service: ${service.uuid}');
    for (final char in service.characteristics) {
      print('  Characteristic: ${char.uuid}');
      print('    Properties: ${char.properties}');
    }
  }
}
```

### Data Transfer

```dart
Future<void> setupDataTransfer(String deviceId) async {
  // Nordic UART Service UUIDs
  const serviceUUID = BleSerialUUIDs.nordicUartService;
  const rxChar = BleSerialUUIDs.nordicUartRx; // We write to this
  const txChar = BleSerialUUIDs.nordicUartTx; // We read from this

  // Listen for incoming data
  IosBle.onCharacteristicChanged.listen((value) {
    if (value.characteristicUUID == txChar) {
      print('Received: ${value.data}');
    }
  });

  // Enable notifications on TX characteristic
  await IosBle.setNotify(
    deviceId: deviceId,
    serviceUUID: serviceUUID,
    characteristicUUID: txChar,
    enable: true,
  );

  // Send data
  final data = Uint8List.fromList([0x01, 0x02, 0x03]);
  await IosBle.write(
    deviceId: deviceId,
    serviceUUID: serviceUUID,
    characteristicUUID: rxChar,
    data: data,
    withResponse: true,
  );
}
```

### Using ArduinoPort Abstraction

```dart
Future<void> useBlePort() async {
  // Open BLE port with Nordic UART Service
  final port = await ArduinoPort.openIosBle(
    'device-uuid-here',
    serviceUUID: BleSerialUUIDs.nordicUartService,
    txCharacteristicUUID: BleSerialUUIDs.nordicUartTx,
    rxCharacteristicUUID: BleSerialUUIDs.nordicUartRx,
  );

  try {
    // Use same API as desktop
    port.onPacketReceived.listen((packet) {
      print('Received: $packet');
    });

    port.startAsyncReceive();

    await port.sendPacket(Uint8List.fromList([0x01, 0x02]));
  } finally {
    await port.close();
  }
}
```

### Common BLE Service UUIDs

```dart
// Nordic UART Service (most common for Arduino BLE)
BleSerialUUIDs.nordicUartService;  // 6E400001-B5A3-F393-E0A9-E50E24DCCA9E
BleSerialUUIDs.nordicUartRx;       // 6E400002-B5A3-F393-E0A9-E50E24DCCA9E (write)
BleSerialUUIDs.nordicUartTx;       // 6E400003-B5A3-F393-E0A9-E50E24DCCA9E (notify)
```

---

## Cross-Platform Patterns

### Platform Detection

```dart
import 'dart:io';
import 'package:just_arduino_link/just_arduino_link.dart';

ArduinoPort? getPort() {
  if (Platform.isAndroid) {
    // Use Android USB
    return null; // See Android-specific code
  } else if (Platform.isIOS) {
    // Use iOS BLE
    return null; // See iOS-specific code
  } else {
    // Desktop: use serial
    return null; // See desktop-specific code
  }
}
```

### Unified Connection Manager

```dart
class ArduinoConnectionManager {
  ArduinoPort? _port;

  bool get isConnected => _port?.isOpen ?? false;

  Future<void> autoConnect() async {
    if (Platform.isAndroid) {
      await _connectAndroid();
    } else if (Platform.isIOS) {
      await _connectIos();
    } else {
      await _connectDesktop();
    }
  }

  Future<void> _connectDesktop() async {
    final ports = await ArduinoPort.enumerate();
    final arduino = ports.firstWhere(
      (p) => p.isArduino,
      orElse: () => throw Exception('No Arduino found'),
    );
    _port = await ArduinoPort.open(arduino.name);
  }

  Future<void> _connectAndroid() async {
    final devices = await AndroidUsb.getArduinoDevices();
    if (devices.isEmpty) throw Exception('No Arduino found');

    final device = devices.first;
    await AndroidUsb.requestPermission(device.deviceId);
    _port = await ArduinoPort.openAndroidUsb(device.deviceId);
  }

  Future<void> _connectIos() async {
    IosBle.initialize();

    // Scan for devices
    await IosBle.startScan(
      serviceUUIDs: [BleSerialUUIDs.nordicUartService],
      timeoutMs: 5000,
    );
    await Future.delayed(Duration(seconds: 5));
    await IosBle.stopScan();

    final devices = await IosBle.getDiscoveredDevices();
    if (devices.isEmpty) throw Exception('No BLE device found');

    _port = await ArduinoPort.openIosBle(devices.first.deviceId);
  }

  Future<void> send(Uint8List data) async {
    await _port?.sendPacket(data);
  }

  Stream<Uint8List>? get onReceived => _port?.onPacketReceived;

  Future<void> disconnect() async {
    await _port?.close();
    _port = null;
  }
}
```

---

## Error Handling

### Exception Types

```dart
try {
  await port.sendPacket(data);
} on JalException catch (e) {
  switch (e.error) {
    case JalError.portNotFound:
      print('Port not found');
      break;
    case JalError.portOpenFailed:
      print('Could not open port');
      break;
    case JalError.permissionDenied:
      print('Permission denied');
      break;
    case JalError.timeout:
      print('Operation timed out');
      break;
    case JalError.deviceBusy:
      print('Device is busy');
      break;
    default:
      print('Error: ${e.error.name} - ${e.message}');
  }
}
```

### Error Codes

| Error | Code | Description |
|-------|------|-------------|
| `ok` | 0 | Success |
| `nullPtr` | -1 | Null pointer passed to function |
| `bufferOverflow` | -2 | Output buffer too small |
| `invalidEncoding` | -3 | Invalid COBS encoding |
| `portNotFound` | -4 | Serial port not found |
| `portOpenFailed` | -5 | Failed to open port |
| `portClosed` | -6 | Port is not open |
| `readFailed` | -7 | Read operation failed |
| `writeFailed` | -8 | Write operation failed |
| `timeout` | -9 | Operation timed out |
| `permissionDenied` | -10 | Permission denied |
| `deviceBusy` | -11 | Device is busy |

### Retry Pattern

```dart
Future<T> withRetry<T>(
  Future<T> Function() operation, {
  int maxRetries = 3,
  Duration delay = const Duration(milliseconds: 500),
}) async {
  int attempt = 0;
  while (true) {
    try {
      return await operation();
    } on JalException catch (e) {
      attempt++;
      if (attempt >= maxRetries || e.error == JalError.permissionDenied) {
        rethrow;
      }
      await Future.delayed(delay);
    }
  }
}

// Usage
final response = await withRetry(() => port.receivePacket(timeoutMs: 1000));
```

---

## Best Practices

### 1. Always Initialize and Cleanup

```dart
void main() {
  jalInit();
  try {
    runApp(MyApp());
  } finally {
    // Note: In Flutter, cleanup in app lifecycle
  }
}
```

### 2. Use try/finally for Port Management

```dart
final port = await ArduinoPort.open('/dev/ttyUSB0');
try {
  // Use port
} finally {
  await port.close();
}
```

### 3. Handle Disconnections Gracefully

```dart
port.onError.listen((error) {
  // Log error, attempt reconnection
  _scheduleReconnect();
});
```

### 4. Use Appropriate Timeouts

```dart
// Short timeout for commands
final response = await port.receivePacket(timeoutMs: 500);

// Longer timeout for data transfers
final data = await port.receivePacket(timeoutMs: 5000);
```

### 5. Buffer Received Data Appropriately

```dart
final buffer = BytesBuilder();

port.onPacketReceived.listen((packet) {
  buffer.add(packet);
  if (_isCompleteMessage(buffer.toBytes())) {
    _processMessage(buffer.takeBytes());
  }
});
```

### 6. Platform-Specific UI

```dart
Widget buildConnectionUI() {
  if (Platform.isIOS) {
    return BleScanWidget(); // BLE-specific UI
  } else if (Platform.isAndroid) {
    return UsbDeviceListWidget(); // USB-specific UI
  } else {
    return SerialPortListWidget(); // Desktop UI
  }
}
```
