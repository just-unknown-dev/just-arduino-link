## [0.0.1] - 2026-03-15

Initial release of Just Arduino Link.

### Added

- Cross-platform Arduino communication library for Flutter using Dart FFI and a native C++ backend.
- COBS (Consistent Overhead Byte Stuffing) encode/decode support for robust packet framing.
- Core lifecycle APIs: initialization, cleanup, and native library version reporting.
- Desktop serial support (Windows, macOS, Linux) with configurable serial port settings.
- Android USB support with device enumeration, permission handling, and file descriptor based port opening.
- iOS BLE support for scanning, connecting, service discovery, read/write, and notifications.
- Unified Dart abstractions for platform-specific Arduino communication implementations.
