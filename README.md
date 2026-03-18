# Just Arduino Link

High-performance Flutter package for zero-latency Arduino communication via Dart FFI and C++ backend with COBS protocol.

## Documentation

- [Usage Guide](docs/USAGE.md) - Detailed usage instructions for all platforms
- [Architecture](docs/ARCHITECTURE.md) - Internal design and implementation details
- [API Reference](docs/API.md) - Complete API documentation

## Features

- **Cross-platform serial communication** with Arduino devices
- **COBS (Consistent Overhead Byte Stuffing)** for reliable packet framing
- **Platform-specific optimizations**:
  - Desktop (Windows/macOS/Linux): Native serial port via libserialport
  - Android: USB via libusb with file descriptor passthrough
  - iOS: Bluetooth Low Energy via CoreBluetooth
- **High-performance C++ backend** with zero-copy data handling

## Installation

Add to your `pubspec.yaml`:

```yaml
dependencies:
  just_arduino_link:
    path: packages/just_arduino_link
```

## Quick Start

```dart
import 'package:just_arduino_link/just_arduino_link.dart';
import 'dart:typed_data';

void main() {
  // Initialize the native library
  jalInit();


  // COBS encode/decode example
  final original = Uint8List.fromList([0x01, 0x02, 0x00, 0x03, 0x04]);
  final encoded = Cobs.encode(original);
  final decoded = Cobs.decode(encoded);

  print('Version: ${jalVersion()}');
  print('Original: $original');
  print('Encoded:  $encoded');
  print('Decoded:  $decoded');

  // Cleanup when done
  jalCleanup();
}
```

## Usage

### Initialization

```dart
// Must be called before any other library functions
jalInit();

// Get library version
print(jalVersion());

// Call when done to release resources
jalCleanup();
```

### COBS Encoding/Decoding

COBS eliminates zero bytes from payloads, allowing `0x00` to serve as an unambiguous packet delimiter.

```dart
// Encode data
final data = Uint8List.fromList([0x11, 0x00, 0x22, 0x00, 0x33]);
final encoded = Cobs.encode(data);

// Decode data
final decoded = Cobs.decode(encoded);

// Calculate maximum encoded size
final maxSize = Cobs.maxEncodedSize(data.length);
```

### Desktop Serial Port (Windows/macOS/Linux)

```dart
// List available ports
final ports = DesktopArduinoPort.listPorts();

// Open a port with default config (115200 8N1)
final port = DesktopArduinoPort();
await port.open('/dev/ttyUSB0');

// Or with custom configuration
await port.open('/dev/ttyUSB0', config: PortConfig(
  baudRate: 9600,
  dataBits: 8,
  parity: Parity.none,
  stopBits: StopBits.one,
));

// Read/write data
await port.write(Uint8List.fromList([0x01, 0x02, 0x03]));
final response = await port.read(64);

// Close when done
await port.close();
```

### Android USB

```dart
// Enumerate connected USB devices
final devices = await AndroidUsb.enumerateDevices();

// Request permission for a device
final granted = await AndroidUsb.requestPermission(device.deviceId);

// Open device and get file descriptor
final result = await AndroidUsb.openDevice(device.deviceId);

// Use with AndroidArduinoPort
final port = AndroidArduinoPort();
await port.openWithFd(result.fileDescriptor);
```

### iOS Bluetooth Low Energy

```dart
// Check Bluetooth state
final state = await IosBle.getBluetoothState();

// Scan for devices
IosBle.startScan(onDevice: (device) {
  print('Found: ${device.name}');
});

// Connect to device
await IosBle.connect(deviceId);

// Discover services and characteristics
final services = await IosBle.discoverServices(deviceId);

// Enable notifications and write data
await IosBle.setNotify(deviceId, serviceUuid, characteristicUuid, true);
await IosBle.write(deviceId, serviceUuid, characteristicUuid, data);
```

## API Reference

### Core Functions

| Function | Description |
|----------|-------------|
| `jalInit()` | Initialize the native library (required before use) |
| `jalCleanup()` | Release library resources |
| `jalVersion()` | Get the native library version string |

### Classes

| Class | Description |
|-------|-------------|
| `Cobs` | COBS encoder/decoder with `encode()`, `decode()`, and `maxEncodedSize()` |
| `ArduinoPort` | Abstract base class for platform-specific implementations |
| `DesktopArduinoPort` | Serial port implementation for desktop platforms |
| `AndroidArduinoPort` | USB implementation for Android |
| `IosArduinoPort` | BLE implementation for iOS |
| `AndroidUsb` | Android USB device enumeration and permission handling |
| `IosBle` | iOS Bluetooth Low Energy scanning and communication |

### Configuration

| Class | Description |
|-------|-------------|
| `PortConfig` | Serial port settings (baud rate, data bits, parity, stop bits, flow control) |
| `PortInfo` | Information about discovered serial ports |

## Project Structure

```
just_arduino_link/
├── lib/
│   ├── just_arduino_link.dart              # Main library entry point
│   ├── just_arduino_link_bindings_generated.dart  # FFI bindings (generated)
│   └── src/
│       ├── android_usb.dart                # Android USB via MethodChannel
│       ├── arduino_port.dart               # Cross-platform port abstraction
│       └── ios_ble.dart                    # iOS BLE via MethodChannel
├── src/
│   ├── just_arduino_link.h                 # Public C API header
│   ├── just_arduino_link.cpp               # Native library implementation
│   ├── cobs.h                              # COBS internal header
│   └── cobs.cpp                            # COBS implementation
├── hook/
│   └── build.dart                          # Native build configuration
└── ffigen.yaml                             # FFI binding generator config
```

## Building Native Code

Native components are built automatically by Flutter via the `hook/build.dart` script.

### Regenerating FFI Bindings

If you modify `src/just_arduino_link.h`, regenerate the Dart bindings:

```bash
dart run ffigen --config ffigen.yaml
```

## Error Handling

The library uses `JalException` for error reporting:

```dart
try {
  await port.open('/dev/nonexistent');
} on JalException catch (e) {
  print('Error: ${e.error.name} - ${e.message}');
}
```

Error codes include: `portNotFound`, `portOpenFailed`, `portClosed`, `readFailed`, `writeFailed`, `timeout`, `permissionDenied`, `deviceBusy`, etc.

## License

See [LICENSE](LICENSE) for details.
