// Auto-generated FFI bindings for Just Arduino Link
// Do not manually edit this file.
//
// Regenerate with: dart run ffigen --config ffigen.yaml
//
// ignore_for_file: type=lint, unused_import, camel_case_types, non_constant_identifier_names
import 'dart:ffi' as ffi;

// =============================================================================
// Error codes
// =============================================================================

/// Error codes returned by native functions.
abstract class jal_error_t {
  static const int JAL_OK = 0;
  static const int JAL_ERR_NULL_PTR = -1;
  static const int JAL_ERR_BUFFER_OVERFLOW = -2;
  static const int JAL_ERR_INVALID_ENCODING = -3;
  static const int JAL_ERR_PORT_NOT_FOUND = -4;
  static const int JAL_ERR_PORT_OPEN_FAILED = -5;
  static const int JAL_ERR_PORT_CLOSED = -6;
  static const int JAL_ERR_READ_FAILED = -7;
  static const int JAL_ERR_WRITE_FAILED = -8;
  static const int JAL_ERR_TIMEOUT = -9;
  static const int JAL_ERR_PERMISSION_DENIED = -10;
  static const int JAL_ERR_DEVICE_BUSY = -11;
  static const int JAL_ERR_UNKNOWN = -100;
}

// =============================================================================
// Enums
// =============================================================================

/// Standard baud rates.
abstract class jal_baud_rate_t {
  static const int JAL_BAUD_9600 = 9600;
  static const int JAL_BAUD_19200 = 19200;
  static const int JAL_BAUD_38400 = 38400;
  static const int JAL_BAUD_57600 = 57600;
  static const int JAL_BAUD_115200 = 115200;
  static const int JAL_BAUD_230400 = 230400;
  static const int JAL_BAUD_460800 = 460800;
  static const int JAL_BAUD_921600 = 921600;
}

/// Data bits per character.
abstract class jal_data_bits_t {
  static const int JAL_DATA_BITS_5 = 5;
  static const int JAL_DATA_BITS_6 = 6;
  static const int JAL_DATA_BITS_7 = 7;
  static const int JAL_DATA_BITS_8 = 8;
}

/// Parity modes.
abstract class jal_parity_t {
  static const int JAL_PARITY_NONE = 0;
  static const int JAL_PARITY_ODD = 1;
  static const int JAL_PARITY_EVEN = 2;
  static const int JAL_PARITY_MARK = 3;
  static const int JAL_PARITY_SPACE = 4;
}

/// Stop bits.
abstract class jal_stop_bits_t {
  static const int JAL_STOP_BITS_1 = 1;
  static const int JAL_STOP_BITS_1_5 = 3;
  static const int JAL_STOP_BITS_2 = 2;
}

/// Flow control modes.
abstract class jal_flow_control_t {
  static const int JAL_FLOW_NONE = 0;
  static const int JAL_FLOW_HARDWARE = 1;
  static const int JAL_FLOW_SOFTWARE = 2;
}

// =============================================================================
// Structures
// =============================================================================

/// Result structure for COBS decode operation.
final class cobs_decode_result_t extends ffi.Struct {
  /// Number of bytes in the decoded output (valid only if error == JAL_OK)
  @ffi.Size()
  external int decoded_len;

  /// Error code (JAL_OK on success)
  @ffi.Int32()
  external int error;
}

/// Serial port configuration structure.
final class jal_port_config_t extends ffi.Struct {
  @ffi.Int32()
  external int baud_rate;

  @ffi.Int32()
  external int data_bits;

  @ffi.Int32()
  external int parity;

  @ffi.Int32()
  external int stop_bits;

  @ffi.Int32()
  external int flow_control;
}

/// Serial port information structure.
final class jal_port_info_t extends ffi.Struct {
  external ffi.Pointer<ffi.Char> port_name;
  external ffi.Pointer<ffi.Char> description;
  external ffi.Pointer<ffi.Char> manufacturer;
  external ffi.Pointer<ffi.Char> serial_number;

  @ffi.Uint16()
  external int vendor_id;

  @ffi.Uint16()
  external int product_id;
}

/// Port list structure.
final class jal_port_list_t extends ffi.Struct {
  external ffi.Pointer<jal_port_info_t> ports;

  @ffi.Size()
  external int count;
}

/// Opaque port handle type
final class jal_port_handle extends ffi.Opaque {}

// =============================================================================
// COBS API
// =============================================================================

/// Calculate the maximum encoded size for a given input length.
@ffi.Native<ffi.Size Function(ffi.Size)>(symbol: 'jal_cobs_max_encoded_size')
external int jal_cobs_max_encoded_size(int input_len);

/// Encode data using COBS algorithm.
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
  )
>(symbol: 'jal_cobs_encode')
external int jal_cobs_encode(
  ffi.Pointer<ffi.Uint8> input,
  int input_len,
  ffi.Pointer<ffi.Uint8> output,
  int output_capacity,
);

/// Decode COBS-encoded data in-place.
@ffi.Native<cobs_decode_result_t Function(ffi.Pointer<ffi.Uint8>, ffi.Size)>(
  symbol: 'jal_cobs_decode_inplace',
)
external cobs_decode_result_t jal_cobs_decode_inplace(
  ffi.Pointer<ffi.Uint8> buffer,
  int encoded_len,
);

// =============================================================================
// Library lifecycle
// =============================================================================

/// Initialize the library.
@ffi.Native<ffi.Int32 Function()>(symbol: 'jal_init')
external int jal_init();

/// Cleanup library resources.
@ffi.Native<ffi.Void Function()>(symbol: 'jal_cleanup')
external void jal_cleanup();

/// Get the library version string.
@ffi.Native<ffi.Pointer<ffi.Char> Function()>(symbol: 'jal_version')
external ffi.Pointer<ffi.Char> jal_version();

// =============================================================================
// Memory management
// =============================================================================

/// Allocate memory that can be freed by jal_free.
@ffi.Native<ffi.Pointer<ffi.Void> Function(ffi.Size)>(symbol: 'jal_malloc')
external ffi.Pointer<ffi.Void> jal_malloc(int size);

/// Free memory allocated by jal_malloc.
@ffi.Native<ffi.Void Function(ffi.Pointer<ffi.Void>)>(symbol: 'jal_free')
external void jal_free(ffi.Pointer<ffi.Void> ptr);

// =============================================================================
// Default configuration
// =============================================================================

/// Get default port configuration (115200 8N1, no flow control).
@ffi.Native<jal_port_config_t Function()>(symbol: 'jal_default_config')
external jal_port_config_t jal_default_config();

// =============================================================================
// Callback types
// =============================================================================

/// Callback function type for receiving decoded packets.
typedef jal_packet_callback_t =
    ffi.Pointer<
      ffi.NativeFunction<
        ffi.Void Function(
          ffi.Pointer<ffi.Void>,
          ffi.Pointer<ffi.Uint8>,
          ffi.Size,
        )
      >
    >;

/// Callback function type for error notifications.
typedef jal_error_callback_t =
    ffi.Pointer<
      ffi.NativeFunction<ffi.Void Function(ffi.Pointer<ffi.Void>, ffi.Int32)>
    >;

// =============================================================================
// Callback registration
// =============================================================================

/// Register a Dart-side packet callback.
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    jal_packet_callback_t,
    ffi.Pointer<ffi.Void>,
  )
>(symbol: 'jal_register_packet_callback')
external int jal_register_packet_callback(
  ffi.Pointer<jal_port_handle> handle,
  jal_packet_callback_t callback,
  ffi.Pointer<ffi.Void> context,
);

/// Register a Dart-side error callback.
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    jal_error_callback_t,
    ffi.Pointer<ffi.Void>,
  )
>(symbol: 'jal_register_error_callback')
external int jal_register_error_callback(
  ffi.Pointer<jal_port_handle> handle,
  jal_error_callback_t callback,
  ffi.Pointer<ffi.Void> context,
);

// =============================================================================
// Port enumeration
// =============================================================================

/// Enumerate available serial ports.
@ffi.Native<ffi.Pointer<jal_port_list_t> Function()>(
  symbol: 'jal_enumerate_ports',
)
external ffi.Pointer<jal_port_list_t> jal_enumerate_ports();

/// Free a port list returned by jal_enumerate_ports().
@ffi.Native<ffi.Void Function(ffi.Pointer<jal_port_list_t>)>(
  symbol: 'jal_free_port_list',
)
external void jal_free_port_list(ffi.Pointer<jal_port_list_t> list);

// =============================================================================
// Serial port operations
// =============================================================================

/// Open a serial port.
@ffi.Native<
  ffi.Pointer<jal_port_handle> Function(
    ffi.Pointer<ffi.Char>,
    ffi.Pointer<jal_port_config_t>,
  )
>(symbol: 'jal_open_port')
external ffi.Pointer<jal_port_handle> jal_open_port(
  ffi.Pointer<ffi.Char> port_name,
  ffi.Pointer<jal_port_config_t> config,
);

/// Close a serial port.
@ffi.Native<ffi.Void Function(ffi.Pointer<jal_port_handle>)>(
  symbol: 'jal_close_port',
)
external void jal_close_port(ffi.Pointer<jal_port_handle> handle);

/// Check if a port is open.
@ffi.Native<ffi.Bool Function(ffi.Pointer<jal_port_handle>)>(
  symbol: 'jal_is_port_open',
)
external bool jal_is_port_open(ffi.Pointer<jal_port_handle> handle);

/// Get the last error code for a port.
@ffi.Native<ffi.Int32 Function(ffi.Pointer<jal_port_handle>)>(
  symbol: 'jal_get_last_error',
)
external int jal_get_last_error(ffi.Pointer<jal_port_handle> handle);

// =============================================================================
// Synchronous I/O
// =============================================================================

/// Write raw bytes to the port (blocking).
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
  )
>(symbol: 'jal_write_raw')
external int jal_write_raw(
  ffi.Pointer<jal_port_handle> handle,
  ffi.Pointer<ffi.Uint8> data,
  int len,
  int timeout_ms,
);

/// Read raw bytes from the port (blocking).
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
  )
>(symbol: 'jal_read_raw')
external int jal_read_raw(
  ffi.Pointer<jal_port_handle> handle,
  ffi.Pointer<ffi.Uint8> buffer,
  int buffer_size,
  int timeout_ms,
);

// =============================================================================
// Packet-based I/O
// =============================================================================

/// Send a packet with COBS encoding (blocking).
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
  )
>(symbol: 'jal_send_packet')
external int jal_send_packet(
  ffi.Pointer<jal_port_handle> handle,
  ffi.Pointer<ffi.Uint8> payload,
  int payload_len,
  int timeout_ms,
);

/// Receive a packet with COBS decoding (blocking).
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
    ffi.Uint32,
  )
>(symbol: 'jal_receive_packet')
external int jal_receive_packet(
  ffi.Pointer<jal_port_handle> handle,
  ffi.Pointer<ffi.Uint8> buffer,
  int buffer_size,
  int timeout_ms,
);

// =============================================================================
// Asynchronous I/O
// =============================================================================

/// Start background packet reception.
@ffi.Native<ffi.Int32 Function(ffi.Pointer<jal_port_handle>)>(
  symbol: 'jal_start_async_receive',
)
external int jal_start_async_receive(ffi.Pointer<jal_port_handle> handle);

/// Stop background packet reception.
@ffi.Native<ffi.Int32 Function(ffi.Pointer<jal_port_handle>)>(
  symbol: 'jal_stop_async_receive',
)
external int jal_stop_async_receive(ffi.Pointer<jal_port_handle> handle);

/// Check if async receive is running.
@ffi.Native<ffi.Bool Function(ffi.Pointer<jal_port_handle>)>(
  symbol: 'jal_is_async_running',
)
external bool jal_is_async_running(ffi.Pointer<jal_port_handle> handle);

/// Send a packet asynchronously (non-blocking).
@ffi.Native<
  ffi.Int32 Function(
    ffi.Pointer<jal_port_handle>,
    ffi.Pointer<ffi.Uint8>,
    ffi.Size,
  )
>(symbol: 'jal_send_packet_async')
external int jal_send_packet_async(
  ffi.Pointer<jal_port_handle> handle,
  ffi.Pointer<ffi.Uint8> payload,
  int payload_len,
);

// =============================================================================
// Android USB API (Android only)
// =============================================================================

/// Create a port handle from an Android USB file descriptor.
///
/// This function wraps an Android USB file descriptor (obtained via UsbDeviceConnection.getFileDescriptor())
/// using libusb_wrap_sys_device() with LIBUSB_OPTION_WEAK_AUTHORITY.
///
/// The caller is responsible for:
/// 1. Obtaining USB permission from Android first
/// 2. Opening the USB device to get the FD
/// 3. Calling jal_close_port() when done
///
/// Parameters:
/// - fd: The file descriptor from Android UsbDeviceConnection
///
/// Returns:
/// - A valid port handle pointer on success
/// - nullptr on failure (check errno for details)
///
/// Note: This symbol is only available on Android builds.
@ffi.Native<ffi.Pointer<jal_port_handle> Function(ffi.Int32)>(
  symbol: 'jal_android_create_from_fd',
  isLeaf: true,
)
external ffi.Pointer<jal_port_handle> jal_android_create_from_fd(int fd);
