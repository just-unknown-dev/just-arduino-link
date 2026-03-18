# Just Arduino Link - Architecture

This document describes the internal architecture of Just Arduino Link, a high-performance Flutter package for zero-latency Arduino communication.

## Table of Contents

- [Overview](#overview)
- [Design Principles](#design-principles)
- [Layer Architecture](#layer-architecture)
- [Native Code Architecture](#native-code-architecture)
- [Platform Abstraction](#platform-abstraction)
- [Data Flow](#data-flow)
- [Memory Management](#memory-management)
- [Threading Model](#threading-model)
- [Build System](#build-system)

---

## Overview

Just Arduino Link is a Flutter FFI package that bridges Dart code with native C++ implementations for high-performance serial communication. The library provides a unified API across multiple platforms while leveraging platform-specific optimizations.

```
┌─────────────────────────────────────────────────────────────────────┐
│                          Flutter Application                        │
├─────────────────────────────────────────────────────────────────────┤
│                       just_arduino_link (Dart)                      │
│  ┌───────────────┐  ┌──────────────┐  ┌──────────────────────────┐  │
│  │   ArduinoPort │  │     Cobs     │  │  Platform Abstractions   │  │
│  │  (Unified API)│  │   (Encoder)  │  │ (AndroidUsb / IosBle)    │  │
│  └──────┬────────┘  └──────┬───────┘  └────────────┬─────────────┘  │
├─────────┼─────────────────┼────────────────────────┼────────────────┤
│         │     Dart FFI    │                        │                │
│         │                 │                   MethodChannel         │
├─────────┼─────────────────┼────────────────────────┼────────────────┤
│  ┌──────▼─────────────────▼──────┐         ┌──────▼───────────────┐ │
│  │    Native Library (C++)       │         │   Platform Plugins   │ │
│  │  ┌─────────┐  ┌────────────┐  │         │  ┌────────────────┐  │ │
│  │  │  COBS   │  │  Serial HAL│  │         │  │ Android (Kt)   │  │ │
│  │  └─────────┘  └────────────┘  │         │  │ iOS (Swift)    │  │ │
│  └───────────────────────────────┘         └──────────────────────┘ │
└─────────────────────────────────────────────────────────────────────┘
```

---

## Design Principles

### 1. Zero-Copy Where Possible

Data transfers minimize memory allocations and copies:
- COBS decoding is performed in-place
- Native buffers are directly accessed via FFI pointers
- Callback data is valid only during callback execution

### 2. Platform-First Approach

Each platform uses its native APIs for optimal performance:
- **Desktop**: libserialport for cross-platform serial I/O
- **Android**: USB Host API with file descriptor passthrough to native code
- **iOS**: CoreBluetooth via Swift, communicating through MethodChannel

### 3. Fail-Fast Error Handling

All errors are returned as typed error codes:
- Negative return values indicate errors
- Error codes map to descriptive enum values
- Exceptions provide context messages

### 4. Thread Safety

Asynchronous operations use proper synchronization:
- Native callbacks are invoked on background threads
- Dart isolates receive data through `NativeCallable`
- Stream controllers handle thread transitions

---

## Layer Architecture

### Layer 1: Application Layer (Dart)

The top-level API that applications interact with.

```dart
// High-level unified API
class ArduinoPort {
  Stream<Uint8List> get onPacketReceived;
  Future<void> sendPacket(Uint8List payload);
  Future<Uint8List> receivePacket({int timeoutMs});
}

// COBS encoding/decoding
class Cobs {
  static Uint8List encode(Uint8List input);
  static Uint8List decode(Uint8List encoded);
}

// Library lifecycle
void jalInit();
void jalCleanup();
String jalVersion();
```

### Layer 2: Platform Abstraction Layer (Dart)

Platform-specific implementations that conform to the unified API.

```
ArduinoPort (abstract)
    │
    ├── DesktopArduinoPort      // FFI → Native HAL
    │       │
    │       └── Uses: jal_open_port(), jal_send_packet(), etc.
    │
    ├── AndroidArduinoPort      // MethodChannel → Kotlin → FFI
    │       │
    │       └── Uses: AndroidUsb.openDevice() → FD → jal_create_port_from_fd()
    │
    └── IosArduinoPort          // MethodChannel → Swift
            │
            └── Uses: IosBle.connect(), IosBle.write(), etc.
```

### Layer 3: FFI Binding Layer (Generated)

Auto-generated bindings from `just_arduino_link.h` using `ffigen`.

```dart
// Generated file: just_arduino_link_bindings_generated.dart
@ffi.Native<ffi.Int32 Function(ffi.Pointer<ffi.Uint8>, ffi.Size, ...)>()
external int jal_cobs_encode(...);
```

### Layer 4: Native Implementation (C++)

Core algorithms and platform HAL implementations.

```
src/
├── just_arduino_link.h     // Public C API (FFI boundary)
├── just_arduino_link.cpp   // Library initialization, port management
├── cobs.h                  // COBS internal header
├── cobs.cpp                // COBS encode/decode implementation
└── android_usb.cpp         // Android-specific USB via FD
```

---

## Native Code Architecture

### Public API Header (`just_arduino_link.h`)

The header defines the FFI boundary with `extern "C"` linkage:

```c
// Platform-specific export macros
#if defined(_WIN32)
  #define JAL_EXPORT __declspec(dllexport)
#else
  #define JAL_EXPORT __attribute__((visibility("default")))
#endif

// Error codes
typedef enum {
    JAL_OK = 0,
    JAL_ERR_NULL_PTR = -1,
    JAL_ERR_BUFFER_OVERFLOW = -2,
    // ...
} jal_error_t;

// COBS API
JAL_EXPORT size_t jal_cobs_max_encoded_size(size_t input_len);
JAL_EXPORT int32_t jal_cobs_encode(const uint8_t* input, size_t input_len,
                                    uint8_t* output, size_t output_capacity);
JAL_EXPORT cobs_decode_result_t jal_cobs_decode_inplace(uint8_t* buffer,
                                                         size_t encoded_len);

// Serial port API
JAL_EXPORT jal_port_handle_t* jal_open_port(const char* port_name,
                                            const jal_port_config_t* config);
JAL_EXPORT int32_t jal_send_packet(jal_port_handle_t* handle,
                                   const uint8_t* data, size_t len,
                                   int timeout_ms);
```

### COBS Implementation (`cobs.cpp`)

Efficient COBS encoding/decoding in a separate module:

```cpp
namespace jal {
namespace cobs {

constexpr uint8_t kMaxBlockSize = 254;

int32_t encode(const uint8_t* input, size_t input_len,
               uint8_t* output, size_t output_capacity) {
    // Overhead byte pointer
    uint8_t* overhead = output++;
    uint8_t block_len = 1;

    for (size_t i = 0; i < input_len; i++) {
        if (input[i] == 0) {
            // End of block, write overhead
            *overhead = block_len;
            overhead = output++;
            block_len = 1;
        } else {
            *output++ = input[i];
            if (++block_len == 255) {
                // Maximum block reached
                *overhead = block_len;
                overhead = output++;
                block_len = 1;
            }
        }
    }
    *overhead = block_len;

    return output - original_output;
}

} // namespace cobs
} // namespace jal
```

### Serial Port Handle

Opaque handle type encapsulates platform-specific port state:

```cpp
struct jal_port_handle {
    // Platform-specific serial port instance
    void* native_port;

    // Configuration
    jal_port_config_t config;

    // Async receive state
    bool async_running;
    std::thread* receive_thread;

    // Callbacks
    jal_packet_callback_t packet_callback;
    jal_error_callback_t error_callback;
    void* callback_context;

    // Receive buffer for packet accumulation
    uint8_t receive_buffer[JAL_MAX_PACKET_SIZE];
    size_t buffer_pos;
};
```

---

## Platform Abstraction

### Desktop (Windows/macOS/Linux)

Direct FFI calls to native serial library:

```
Flutter App
    │
    ▼
DesktopArduinoPort (Dart)
    │
    ▼ FFI
jal_open_port() / jal_send_packet() (C++)
    │
    ▼
libserialport (Native)
    │
    ▼
OS Serial Driver
```

### Android

USB access requires Android-specific permission handling:

```
Flutter App
    │
    ▼
AndroidArduinoPort (Dart)
    │
    ├─────────────────────┐
    ▼                     ▼
AndroidUsb (Dart)    FFI (after FD acquired)
    │                     │
    ▼ MethodChannel       ▼
JustArduinoLinkPlugin   jal_create_port_from_fd() (C++)
(Kotlin)                  │
    │                     ▼
    ▼                 libusb (Native)
UsbManager (Android)      │
    │                     ▼
    ▼                 USB Driver
UsbDeviceConnection
    │
    └──► FileDescriptor ──┘
```

Key flow:
1. Dart requests device list via MethodChannel
2. Kotlin queries Android UsbManager
3. User grants permission (system dialog)
4. Kotlin opens device, gets file descriptor
5. FD passed back to Dart, then to native via FFI
6. Native code uses FD for direct I/O

### iOS

BLE communication through Swift plugin:

```
Flutter App
    │
    ▼
IosArduinoPort (Dart)
    │
    ▼
IosBle (Dart)
    │
    ▼ MethodChannel
JustArduinoLinkPlugin (Swift)
    │
    ▼
CoreBluetooth Framework
    │
    ▼
Bluetooth Hardware
```

Key flow:
1. Dart initiates scan via MethodChannel
2. Swift CBCentralManager scans for peripherals
3. Device discovery events sent back via MethodChannel
4. Connection, service discovery via MethodChannel calls
5. Data transfer through characteristic read/write/notify

---

## Data Flow

### Sending Data (Desktop)

```
1. App calls port.sendPacket(data)
   │
2. DesktopArduinoPort.sendPacket()
   │
3. Allocate native memory: malloc<Uint8>(data.length)
   │
4. Copy data to native: ptr.asTypedList().setAll(0, data)
   │
5. Call FFI: jal_send_packet(handle, ptr, len, timeout)
   │
6. Native: COBS encode → write to serial port
   │
7. Free native memory: malloc.free(ptr)
   │
8. Return result to Dart
```

### Receiving Data (Async)

```
1. App calls port.startAsyncReceive()
   │
2. Native: Start background thread
   │
3. Background thread: Loop reading from port
   │
4. On packet complete: Call registered callback
   │
5. NativeCallable: Marshal to Dart isolate
   │
6. StreamController: Add packet to stream
   │
7. App receives via: port.onPacketReceived.listen()
```

---

## Memory Management

### Dart Side

```dart
// Allocate native memory
final ptr = malloc<Uint8>(size);

try {
  // Use memory
  ptr.asTypedList(size).setAll(0, data);
  final result = bindings.native_function(ptr, size);
} finally {
  // Always free
  malloc.free(ptr);
}
```

### Native Side

```cpp
// Returned memory owned by caller
JAL_EXPORT jal_port_list_t* jal_enumerate_ports() {
    auto* list = new jal_port_list_t();
    // ... populate list ...
    return list;
}

// Must be called to free
JAL_EXPORT void jal_free_port_list(jal_port_list_t* list) {
    if (list) {
        for (size_t i = 0; i < list->count; i++) {
            free(list->ports[i].port_name);
            // ... free other strings ...
        }
        delete list;
    }
}
```

### Callback Memory

```cpp
// Data is valid ONLY during callback execution
typedef void (*jal_packet_callback_t)(
    void* context,
    const uint8_t* data,  // Valid only during callback!
    size_t len
);

// Dart must copy if needed:
void _onPacketReceived(Pointer<Void> ctx, Pointer<Uint8> data, int len) {
    // Copy to Dart-managed memory
    final packet = Uint8List.fromList(data.asTypedList(len));
    _controller.add(packet);
}
```

---

## Threading Model

### Dart Isolate

Main Flutter isolate handles:
- UI updates
- API calls
- Stream subscriptions

### Native Background Thread

Async receive runs on native thread:
- Reads from serial port
- Accumulates packet data
- Invokes callbacks on packet complete

### Thread Communication

```
Native Thread                    Dart Isolate
     │                                │
     │ (packet received)              │
     │                                │
     ▼                                │
 Callback invoked                     │
     │                                │
     │── NativeCallable.listener ────►│
     │                                │
     │                                ▼
     │                         StreamController.add()
     │                                │
     │                                ▼
     │                         App receives packet
```

### Synchronization

```cpp
class PortHandle {
    std::mutex mutex_;
    std::condition_variable cv_;
    bool async_running_;

    void startAsync() {
        std::lock_guard<std::mutex> lock(mutex_);
        async_running_ = true;
        // Start thread
    }

    void stopAsync() {
        {
            std::lock_guard<std::mutex> lock(mutex_);
            async_running_ = false;
        }
        cv_.notify_all();
        // Join thread
    }
};
```

---

## Build System

### Native Build (`hook/build.dart`)

Uses `native_toolchain_c` for cross-platform compilation:

```dart
void main(List<String> args) async {
  await build(args, (input, output) async {
    final targetOS = input.config.code.targetOS;

    // Platform-specific flags
    final cppFlags = <String>['-std=c++17', '-fPIC'];

    if (targetOS != OS.windows) {
      cppFlags.addAll(['-fvisibility=hidden']);
    }

    // Sources
    final sources = ['src/just_arduino_link.cpp', 'src/cobs.cpp'];
    if (targetOS == OS.android) {
      sources.add('src/android_usb.cpp');
    }

    final cbuilder = CBuilder.library(
      name: 'just_arduino_link',
      sources: sources,
      flags: cppFlags,
      language: Language.cpp,
    );

    await cbuilder.run(input: input, output: output);
  });
}
```

### FFI Binding Generation

`ffigen.yaml` configuration:

```yaml
name: JustArduinoLinkBindings
output: "lib/just_arduino_link_bindings_generated.dart"
headers:
  entry-points:
    - "src/just_arduino_link.h"
compiler-opts:
  - "-Isrc"
functions:
  include:
    - "jal_.*"
structs:
  include:
    - "jal_.*"
    - "cobs_.*"
enums:
  include:
    - "jal_.*"
```

Generate bindings:
```bash
dart run ffigen --config ffigen.yaml
```

### Build Matrix

| Platform | Architecture | Native Toolchain | Output |
|----------|--------------|------------------|--------|
| Windows | x64 | MSVC/Clang | just_arduino_link.dll |
| macOS | arm64, x64 | Clang | libjust_arduino_link.dylib |
| Linux | x64 | GCC/Clang | libjust_arduino_link.so |
| Android | arm64-v8a, armeabi-v7a, x86_64 | NDK | libjust_arduino_link.so |
| iOS | arm64 | Xcode | libjust_arduino_link.a |

---

## Directory Structure

```
just_arduino_link/
├── lib/
│   ├── just_arduino_link.dart                    # Main entry point
│   ├── just_arduino_link_bindings_generated.dart # FFI bindings
│   └── src/
│       ├── android_usb.dart                      # Android MethodChannel
│       ├── arduino_port.dart                     # Port abstraction
│       └── ios_ble.dart                          # iOS MethodChannel
│
├── src/                                          # Native C++ code
│   ├── just_arduino_link.h                       # Public C API
│   ├── just_arduino_link.cpp                     # Main implementation
│   ├── cobs.h                                    # COBS header
│   ├── cobs.cpp                                  # COBS implementation
│   └── android_usb.cpp                           # Android USB native
│
├── android/                                      # Android plugin
│   └── src/main/kotlin/.../JustArduinoLinkPlugin.kt
│
├── ios/                                          # iOS plugin
│   └── Classes/JustArduinoLinkPlugin.swift
│
├── hook/
│   └── build.dart                                # Native build config
│
├── ffigen.yaml                                   # FFI generator config
└── pubspec.yaml                                  # Package manifest
```
