# Just Arduino Link - API Reference

Complete API documentation for Just Arduino Link.

## Table of Contents

- [Library Functions](#library-functions)
- [COBS Class](#cobs-class)
- [ArduinoPort Class](#arduinoport-class)
- [DesktopArduinoPort Class](#desktoparduinoport-class)
- [AndroidArduinoPort Class](#androidarduinoport-class)
- [IosArduinoPort Class](#iosarduinoport-class)
- [AndroidUsb Class](#androidusb-class)
- [IosBle Class](#iosble-class)
- [Configuration Classes](#configuration-classes)
- [Data Classes](#data-classes)
- [Enumerations](#enumerations)
- [Exceptions](#exceptions)
- [Native API (C)](#native-api-c)

---

## Library Functions

### `jalInit()`

Initialize the native library.

```dart
void jalInit()
```

**Throws:** `JalException` if initialization fails.

**Notes:**
- Must be called before any other library functions
- Safe to call multiple times (subsequent calls are no-ops)
- Typically called in `main()` before `runApp()`

**Example:**
```dart
void main() {
  jalInit();
  runApp(MyApp());
}
```

---

### `jalCleanup()`

Release library resources.

```dart
void jalCleanup()
```

**Notes:**
- Call when the library is no longer needed
- Releases all native resources
- Safe to call multiple times

**Example:**
```dart
@override
void dispose() {
  jalCleanup();
  super.dispose();
}
```

---

### `jalVersion()`

Get the native library version string.

```dart
String jalVersion()
```

**Returns:** Version string (e.g., "1.0.0")

**Example:**
```dart
print('Library version: ${jalVersion()}');
```

---

## Cobs Class

COBS (Consistent Overhead Byte Stuffing) encoder/decoder.

```dart
class Cobs {
  static int maxEncodedSize(int inputLen);
  static Uint8List encode(Uint8List input);
  static Uint8List decode(Uint8List encoded);
}
```

### `Cobs.maxEncodedSize()`

Calculate the maximum encoded size for a given input length.

```dart
static int maxEncodedSize(int inputLen)
```

**Parameters:**
- `inputLen` - Length of input data in bytes

**Returns:** Maximum possible encoded length

**Notes:**
- COBS adds at most 1 byte per 254 input bytes, plus 1 overhead byte
- Formula: `inputLen + (inputLen / 254) + 1`

**Example:**
```dart
final maxSize = Cobs.maxEncodedSize(100);
// maxSize == 101
```

---

### `Cobs.encode()`

Encode data using COBS algorithm.

```dart
static Uint8List encode(Uint8List input)
```

**Parameters:**
- `input` - Data to encode

**Returns:** COBS-encoded data (no zero bytes)

**Throws:** `JalException` on encoding error

**Example:**
```dart
final data = Uint8List.fromList([0x01, 0x00, 0x02]);
final encoded = Cobs.encode(data);
// encoded contains no zero bytes
```

---

### `Cobs.decode()`

Decode COBS-encoded data.

```dart
static Uint8List decode(Uint8List encoded)
```

**Parameters:**
- `encoded` - COBS-encoded data

**Returns:** Decoded original data

**Throws:** `JalException` on decoding error (invalid encoding)

**Example:**
```dart
final encoded = Uint8List.fromList([0x02, 0x01, 0x02, 0x02]);
final decoded = Cobs.decode(encoded);
// decoded == [0x01, 0x00, 0x02]
```

---

## ArduinoPort Class

Abstract base class for Arduino communication ports.

```dart
abstract class ArduinoPort {
  // Properties
  Stream<Uint8List> get onPacketReceived;
  Stream<String> get onError;
  bool get isOpen;
  bool get isAsyncRunning;

  // Methods
  Future<void> sendPacket(Uint8List payload);
  Future<Uint8List> receivePacket({int timeoutMs = 1000});
  void startAsyncReceive();
  void stopAsyncReceive();
  Future<void> close();

  // Static factory methods
  static Future<List<PortInfo>> enumerate();
  static Future<ArduinoPort> open(String portName, {PortConfig config});
  static Future<ArduinoPort> openAndroidUsb(int deviceId);
  static Future<ArduinoPort> openIosBle(String deviceId, {...});
}
```

### Properties

#### `onPacketReceived`

Stream of received packets (COBS-decoded).

```dart
Stream<Uint8List> get onPacketReceived
```

**Example:**
```dart
port.onPacketReceived.listen((packet) {
  print('Received: $packet');
});
```

---

#### `onError`

Stream of error messages.

```dart
Stream<String> get onError
```

**Example:**
```dart
port.onError.listen((error) {
  print('Error: $error');
});
```

---

#### `isOpen`

Whether the port is currently open.

```dart
bool get isOpen
```

---

#### `isAsyncRunning`

Whether async receive is currently running.

```dart
bool get isAsyncRunning
```

---

### Methods

#### `sendPacket()`

Send a packet (will be COBS-encoded).

```dart
Future<void> sendPacket(Uint8List payload)
```

**Parameters:**
- `payload` - Data to send (will be COBS-encoded before transmission)

**Throws:** `Exception` on send failure

**Example:**
```dart
await port.sendPacket(Uint8List.fromList([0x01, 0x02, 0x03]));
```

---

#### `receivePacket()`

Receive a packet (blocking with timeout).

```dart
Future<Uint8List> receivePacket({int timeoutMs = 1000})
```

**Parameters:**
- `timeoutMs` - Timeout in milliseconds (default: 1000)

**Returns:** COBS-decoded packet data

**Throws:** `Exception` on timeout or receive failure

**Example:**
```dart
final response = await port.receivePacket(timeoutMs: 2000);
```

---

#### `startAsyncReceive()`

Start asynchronous packet reception.

```dart
void startAsyncReceive()
```

**Notes:**
- Received packets are delivered via `onPacketReceived` stream
- Must call `stopAsyncReceive()` before closing port

**Example:**
```dart
port.startAsyncReceive();
// Listen for packets via onPacketReceived
```

---

#### `stopAsyncReceive()`

Stop asynchronous packet reception.

```dart
void stopAsyncReceive()
```

---

#### `close()`

Close the port and release resources.

```dart
Future<void> close()
```

**Notes:**
- Always call in a `finally` block or `dispose()` method
- Safe to call multiple times

---

### Static Methods

#### `ArduinoPort.enumerate()`

Enumerate available serial ports.

```dart
static Future<List<PortInfo>> enumerate()
```

**Returns:** List of `PortInfo` for available ports

**Notes:**
- Desktop: Returns serial ports
- Android: Returns USB devices
- iOS: Returns empty list (use BLE scanning instead)

---

#### `ArduinoPort.open()`

Open a serial port by name (desktop only).

```dart
static Future<ArduinoPort> open(
  String portName, {
  PortConfig config = PortConfig.defaultConfig,
})
```

**Parameters:**
- `portName` - Port name (e.g., "COM3", "/dev/ttyUSB0")
- `config` - Port configuration (optional)

**Returns:** Open `ArduinoPort` instance

**Throws:** `UnsupportedError` on mobile platforms

---

#### `ArduinoPort.openAndroidUsb()`

Open an Android USB device by device ID.

```dart
static Future<ArduinoPort> openAndroidUsb(int deviceId)
```

**Parameters:**
- `deviceId` - USB device ID from `UsbDeviceInfo.deviceId`

**Returns:** Open `ArduinoPort` instance

**Throws:** `UnsupportedError` on non-Android platforms

---

#### `ArduinoPort.openIosBle()`

Open an iOS BLE device.

```dart
static Future<ArduinoPort> openIosBle(
  String deviceId, {
  String serviceUUID = BleSerialUUIDs.nordicUartService,
  String txCharacteristicUUID = BleSerialUUIDs.nordicUartTx,
  String rxCharacteristicUUID = BleSerialUUIDs.nordicUartRx,
})
```

**Parameters:**
- `deviceId` - BLE device ID from `BleDeviceInfo.deviceId`
- `serviceUUID` - UART service UUID (default: Nordic UART)
- `txCharacteristicUUID` - TX characteristic UUID
- `rxCharacteristicUUID` - RX characteristic UUID

**Returns:** Open `ArduinoPort` instance

**Throws:** `UnsupportedError` on non-iOS platforms

---

## DesktopArduinoPort Class

Serial port implementation for desktop platforms.

Extends `ArduinoPort` with the same API. Created via `ArduinoPort.open()`.

---

## AndroidArduinoPort Class

USB implementation for Android.

Extends `ArduinoPort` with the same API. Created via `ArduinoPort.openAndroidUsb()`.

---

## IosArduinoPort Class

BLE implementation for iOS.

Extends `ArduinoPort` with the same API. Created via `ArduinoPort.openIosBle()`.

---

## AndroidUsb Class

Android USB device access.

```dart
class AndroidUsb {
  static bool get isSupported;

  static Future<List<UsbDeviceInfo>> enumerateDevices();
  static Future<List<UsbDeviceInfo>> getArduinoDevices();
  static Future<bool> hasPermission(int deviceId);
  static Future<bool> requestPermission(int deviceId);
  static Future<UsbOpenResult> openDevice(int deviceId);
  static Future<void> closeDevice(int deviceId);
}
```

### `AndroidUsb.isSupported`

Returns `true` if running on Android.

```dart
static bool get isSupported
```

---

### `AndroidUsb.enumerateDevices()`

Enumerate all connected USB devices.

```dart
static Future<List<UsbDeviceInfo>> enumerateDevices()
```

**Returns:** List of all USB devices

**Throws:** `UnsupportedError` on non-Android platforms

---

### `AndroidUsb.getArduinoDevices()`

Get only Arduino-compatible USB devices.

```dart
static Future<List<UsbDeviceInfo>> getArduinoDevices()
```

**Returns:** List of devices with known Arduino vendor IDs

---

### `AndroidUsb.hasPermission()`

Check if we have permission for a USB device.

```dart
static Future<bool> hasPermission(int deviceId)
```

**Parameters:**
- `deviceId` - Device ID to check

**Returns:** `true` if permission granted

---

### `AndroidUsb.requestPermission()`

Request permission for a USB device.

```dart
static Future<bool> requestPermission(int deviceId)
```

**Parameters:**
- `deviceId` - Device ID to request permission for

**Returns:** `true` if permission granted, `false` if denied

**Notes:**
- Shows Android system permission dialog
- User must grant permission before device can be opened

---

### `AndroidUsb.openDevice()`

Open a USB device.

```dart
static Future<UsbOpenResult> openDevice(int deviceId)
```

**Parameters:**
- `deviceId` - Device ID to open

**Returns:** `UsbOpenResult` with file descriptor

**Notes:**
- Permission must be granted first

---

### `AndroidUsb.closeDevice()`

Close a USB device.

```dart
static Future<void> closeDevice(int deviceId)
```

**Parameters:**
- `deviceId` - Device ID to close

---

## IosBle Class

iOS BLE (CoreBluetooth) access.

```dart
class IosBle {
  static bool get isSupported;

  // Initialization
  static void initialize();

  // Streams
  static Stream<BleDeviceInfo> get onDeviceDiscovered;
  static Stream<BleCharacteristicValue> get onCharacteristicChanged;
  static Stream<BleConnectionState> get onConnectionStateChanged;
  static Stream<BluetoothState> get onBluetoothStateChanged;

  // Scanning
  static Future<void> startScan({List<String>? serviceUUIDs, int timeoutMs});
  static Future<void> stopScan();
  static Future<bool> isScanning();
  static Future<List<BleDeviceInfo>> getDiscoveredDevices();

  // Connection
  static Future<BleDeviceInfo> connect(String deviceId, {int timeoutMs});
  static Future<void> disconnect(String deviceId);
  static Future<bool> isConnected(String deviceId);
  static Future<List<BleDeviceInfo>> getConnectedDevices();

  // Services
  static Future<List<BleServiceInfo>> discoverServices(String deviceId);
  static Future<bool> setNotify({...});

  // Read/Write
  static Future<void> write({...});
  static Future<Uint8List> read({...});

  // State
  static Future<BluetoothState> getBluetoothState();
}
```

### `IosBle.initialize()`

Initialize BLE event handler.

```dart
static void initialize()
```

**Notes:**
- Must be called before using any BLE methods
- Sets up MethodChannel event listeners
- Safe to call multiple times

---

### `IosBle.startScan()`

Start scanning for BLE devices.

```dart
static Future<void> startScan({
  List<String>? serviceUUIDs,
  int timeoutMs = 10000,
})
```

**Parameters:**
- `serviceUUIDs` - Optional list of service UUIDs to filter by
- `timeoutMs` - Scan timeout in milliseconds (default: 10000)

**Notes:**
- Discovered devices are delivered via `onDeviceDiscovered` stream

---

### `IosBle.stopScan()`

Stop scanning for BLE devices.

```dart
static Future<void> stopScan()
```

---

### `IosBle.connect()`

Connect to a BLE device.

```dart
static Future<BleDeviceInfo> connect(
  String deviceId, {
  int timeoutMs = 30000,
})
```

**Parameters:**
- `deviceId` - Device identifier from `BleDeviceInfo.deviceId`
- `timeoutMs` - Connection timeout in milliseconds (default: 30000)

**Returns:** Connected device info

---

### `IosBle.disconnect()`

Disconnect from a BLE device.

```dart
static Future<void> disconnect(String deviceId)
```

**Parameters:**
- `deviceId` - Device identifier

---

### `IosBle.discoverServices()`

Discover services and characteristics for a connected device.

```dart
static Future<List<BleServiceInfo>> discoverServices(String deviceId)
```

**Parameters:**
- `deviceId` - Connected device identifier

**Returns:** List of services with their characteristics

---

### `IosBle.setNotify()`

Enable or disable notifications for a characteristic.

```dart
static Future<bool> setNotify({
  required String deviceId,
  required String serviceUUID,
  required String characteristicUUID,
  bool enable = true,
})
```

**Parameters:**
- `deviceId` - Device identifier
- `serviceUUID` - Service UUID
- `characteristicUUID` - Characteristic UUID
- `enable` - Enable or disable notifications

**Returns:** `true` if successful

---

### `IosBle.write()`

Write data to a characteristic.

```dart
static Future<void> write({
  required String deviceId,
  required String serviceUUID,
  required String characteristicUUID,
  required Uint8List data,
  bool withResponse = true,
})
```

**Parameters:**
- `deviceId` - Device identifier
- `serviceUUID` - Service UUID
- `characteristicUUID` - Characteristic UUID
- `data` - Data to write
- `withResponse` - Wait for write confirmation (default: true)

---

### `IosBle.read()`

Read data from a characteristic.

```dart
static Future<Uint8List> read({
  required String deviceId,
  required String serviceUUID,
  required String characteristicUUID,
})
```

**Parameters:**
- `deviceId` - Device identifier
- `serviceUUID` - Service UUID
- `characteristicUUID` - Characteristic UUID

**Returns:** Characteristic value

---

### `IosBle.getBluetoothState()`

Get current Bluetooth state.

```dart
static Future<BluetoothState> getBluetoothState()
```

**Returns:** Current Bluetooth state

---

## Configuration Classes

### PortConfig

Serial port configuration.

```dart
class PortConfig {
  final int baudRate;
  final int dataBits;
  final Parity parity;
  final StopBits stopBits;
  final FlowControl flowControl;

  const PortConfig({
    this.baudRate = 115200,
    this.dataBits = 8,
    this.parity = Parity.none,
    this.stopBits = StopBits.one,
    this.flowControl = FlowControl.none,
  });

  static const defaultConfig = PortConfig();
  static const arduino9600 = PortConfig(baudRate: 9600);
}
```

**Fields:**
| Field | Type | Default | Description |
|-------|------|---------|-------------|
| `baudRate` | `int` | 115200 | Baud rate |
| `dataBits` | `int` | 8 | Data bits per character (5-8) |
| `parity` | `Parity` | `none` | Parity mode |
| `stopBits` | `StopBits` | `one` | Stop bits |
| `flowControl` | `FlowControl` | `none` | Flow control mode |

---

### BleSerialUUIDs

Common BLE serial service UUIDs.

```dart
class BleSerialUUIDs {
  static const nordicUartService = '6E400001-B5A3-F393-E0A9-E50E24DCCA9E';
  static const nordicUartRx = '6E400002-B5A3-F393-E0A9-E50E24DCCA9E';  // Write
  static const nordicUartTx = '6E400003-B5A3-F393-E0A9-E50E24DCCA9E';  // Notify
}
```

---

## Data Classes

### PortInfo

Information about a discovered serial port.

```dart
class PortInfo {
  final String name;
  final String? description;
  final String? manufacturer;
  final String? serialNumber;
  final int vendorId;
  final int productId;

  bool get isArduino;
}
```

**Fields:**
| Field | Type | Description |
|-------|------|-------------|
| `name` | `String` | Port name (e.g., "COM3", "/dev/ttyUSB0") |
| `description` | `String?` | Human-readable description |
| `manufacturer` | `String?` | Manufacturer name |
| `serialNumber` | `String?` | Serial number |
| `vendorId` | `int` | USB Vendor ID |
| `productId` | `int` | USB Product ID |
| `isArduino` | `bool` | True if VID matches known Arduino VIDs |

---

### UsbDeviceInfo

Information about a connected USB device (Android).

```dart
class UsbDeviceInfo {
  final int deviceId;
  final String deviceName;
  final int vendorId;
  final int productId;
  final String? manufacturerName;
  final String? productName;
  final String? serialNumber;
  final int deviceClass;
  final int deviceSubclass;
  final int interfaceCount;

  bool get isArduino;
}
```

---

### UsbOpenResult

Result of opening a USB device (Android).

```dart
class UsbOpenResult {
  final int fileDescriptor;
  final int deviceId;
  final String deviceName;
}
```

---

### BleDeviceInfo

Information about a discovered BLE device.

```dart
class BleDeviceInfo {
  final String deviceId;
  final String name;
  final int rssi;
  final Uint8List? manufacturerData;
  final List<String> serviceUUIDs;
  final bool isConnectable;
}
```

---

### BleServiceInfo

Information about a BLE service.

```dart
class BleServiceInfo {
  final String uuid;
  final bool isPrimary;
  final List<BleCharacteristicInfo> characteristics;
}
```

---

### BleCharacteristicInfo

Information about a BLE characteristic.

```dart
class BleCharacteristicInfo {
  final String uuid;
  final List<String> properties;

  bool get canRead;
  bool get canWrite;
  bool get canNotify;
}
```

---

### BleCharacteristicValue

Value from a BLE characteristic notification.

```dart
class BleCharacteristicValue {
  final String deviceId;
  final String serviceUUID;
  final String characteristicUUID;
  final Uint8List data;
}
```

---

### BleConnectionState

BLE connection state change.

```dart
class BleConnectionState {
  final String deviceId;
  final bool isConnected;
  final String? error;
}
```

---

## Enumerations

### JalError

Error codes returned by native functions.

```dart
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
  static JalError fromCode(int code);
}
```

---

### Parity

Serial port parity modes.

```dart
enum Parity {
  none(0),
  odd(1),
  even(2),
  mark(3),
  space(4);

  final int value;
}
```

---

### StopBits

Serial port stop bits.

```dart
enum StopBits {
  one(1),
  onePointFive(3),
  two(2);

  final int value;
}
```

---

### FlowControl

Serial port flow control modes.

```dart
enum FlowControl {
  none(0),
  hardware(1),
  software(2);

  final int value;
}
```

---

### BluetoothState

Bluetooth hardware state.

```dart
enum BluetoothState {
  unknown,
  resetting,
  unsupported,
  unauthorized,
  off,
  on,
}
```

---

## Exceptions

### JalException

Exception thrown when a native error occurs.

```dart
class JalException implements Exception {
  final JalError error;
  final String? message;

  JalException(this.error, [this.message]);

  @override
  String toString() => 'JalException(${error.name})${message != null ? ': $message' : ''}';
}
```

**Example:**
```dart
try {
  await port.sendPacket(data);
} on JalException catch (e) {
  print('Error: ${e.error.name} - ${e.message}');
}
```

---

## Native API (C)

The following functions are exposed via Dart FFI.

### Library Lifecycle

```c
// Initialize the library
JAL_EXPORT int32_t jal_init(void);

// Cleanup library resources
JAL_EXPORT void jal_cleanup(void);

// Get version string
JAL_EXPORT const char* jal_version(void);
```

### COBS API

```c
// Calculate maximum encoded size
JAL_EXPORT size_t jal_cobs_max_encoded_size(size_t input_len);

// Encode data
JAL_EXPORT int32_t jal_cobs_encode(
    const uint8_t* input,
    size_t input_len,
    uint8_t* output,
    size_t output_capacity
);

// Decode in-place
JAL_EXPORT cobs_decode_result_t jal_cobs_decode_inplace(
    uint8_t* buffer,
    size_t encoded_len
);
```

### Serial Port API

```c
// Enumerate available ports
JAL_EXPORT jal_port_list_t* jal_enumerate_ports(void);

// Free port list
JAL_EXPORT void jal_free_port_list(jal_port_list_t* list);

// Open a serial port
JAL_EXPORT jal_port_handle_t* jal_open_port(
    const char* port_name,
    const jal_port_config_t* config
);

// Create port from file descriptor (Android)
JAL_EXPORT jal_port_handle_t* jal_create_port_from_fd(
    int fd,
    const jal_port_config_t* config
);

// Close a port
JAL_EXPORT void jal_close_port(jal_port_handle_t* handle);

// Check if port is open
JAL_EXPORT bool jal_is_port_open(jal_port_handle_t* handle);

// Send a packet
JAL_EXPORT int32_t jal_send_packet(
    jal_port_handle_t* handle,
    const uint8_t* data,
    size_t len,
    int timeout_ms
);

// Receive a packet
JAL_EXPORT int32_t jal_receive_packet(
    jal_port_handle_t* handle,
    uint8_t* buffer,
    size_t buffer_capacity,
    int timeout_ms
);

// Register packet callback
JAL_EXPORT void jal_register_packet_callback(
    jal_port_handle_t* handle,
    jal_packet_callback_t callback,
    void* context
);

// Register error callback
JAL_EXPORT void jal_register_error_callback(
    jal_port_handle_t* handle,
    jal_error_callback_t callback,
    void* context
);

// Start async receive
JAL_EXPORT int32_t jal_start_async_receive(jal_port_handle_t* handle);

// Stop async receive
JAL_EXPORT void jal_stop_async_receive(jal_port_handle_t* handle);
```

### Error Codes

```c
typedef enum {
    JAL_OK = 0,
    JAL_ERR_NULL_PTR = -1,
    JAL_ERR_BUFFER_OVERFLOW = -2,
    JAL_ERR_INVALID_ENCODING = -3,
    JAL_ERR_PORT_NOT_FOUND = -4,
    JAL_ERR_PORT_OPEN_FAILED = -5,
    JAL_ERR_PORT_CLOSED = -6,
    JAL_ERR_READ_FAILED = -7,
    JAL_ERR_WRITE_FAILED = -8,
    JAL_ERR_TIMEOUT = -9,
    JAL_ERR_PERMISSION_DENIED = -10,
    JAL_ERR_DEVICE_BUSY = -11,
    JAL_ERR_UNKNOWN = -100,
} jal_error_t;
```

### Structures

```c
// Port configuration
typedef struct {
    uint32_t baud_rate;
    uint8_t data_bits;
    uint8_t parity;
    uint8_t stop_bits;
    uint8_t flow_control;
} jal_port_config_t;

// Port information
typedef struct {
    char* port_name;
    char* description;
    char* manufacturer;
    char* serial_number;
    uint16_t vendor_id;
    uint16_t product_id;
} jal_port_info_t;

// Port list
typedef struct {
    jal_port_info_t* ports;
    size_t count;
} jal_port_list_t;

// COBS decode result
typedef struct {
    size_t decoded_len;
    jal_error_t error;
} cobs_decode_result_t;
```

### Callback Types

```c
// Packet received callback
typedef void (*jal_packet_callback_t)(
    void* context,
    const uint8_t* data,
    size_t len
);

// Error callback
typedef void (*jal_error_callback_t)(
    void* context,
    int32_t error_code
);
```

### Constants

```c
#define JAL_PACKET_DELIMITER 0x00
#define JAL_MAX_PAYLOAD_SIZE 1024
#define JAL_MAX_PACKET_SIZE (JAL_MAX_PAYLOAD_SIZE + (JAL_MAX_PAYLOAD_SIZE / 254) + 2)
```
