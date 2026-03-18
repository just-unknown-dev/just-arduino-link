/**
 * @file just_arduino_link.h
 * @brief FFI boundary header for Just Arduino Link
 *
 * This header defines the public C API for the native library.
 * All functions are exposed with extern "C" to prevent C++ name mangling
 * and ensure compatibility with Dart FFI.
 */

#ifndef JUST_ARDUINO_LINK_H
#define JUST_ARDUINO_LINK_H

#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// =============================================================================
// Platform-specific export macros
// =============================================================================

#if defined(_WIN32) || defined(__CYGWIN__)
  #ifdef BUILDING_DLL
    #define JAL_EXPORT __declspec(dllexport)
  #else
    #define JAL_EXPORT __declspec(dllimport)
  #endif
#else
  // POSIX: Use visibility attributes to prevent symbol stripping during LTO
  #define JAL_EXPORT __attribute__((visibility("default"))) __attribute__((used))
#endif

// =============================================================================
// Error codes
// =============================================================================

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

// =============================================================================
// COBS (Consistent Overhead Byte Stuffing) API
// =============================================================================

/**
 * @brief Result structure for COBS decode operation.
 *
 * Contains both the decoded length and error status.
 */
typedef struct {
    /** Number of bytes in the decoded output (valid only if error == JAL_OK) */
    size_t decoded_len;
    /** Error code (JAL_OK on success) */
    jal_error_t error;
} cobs_decode_result_t;

/**
 * @brief Calculate the maximum encoded size for a given input length.
 *
 * COBS encoding adds at most 1 byte per 254 bytes of input, plus 1 overhead byte.
 *
 * @param input_len Length of the input data
 * @return Maximum possible encoded length
 */
JAL_EXPORT size_t jal_cobs_max_encoded_size(size_t input_len);

/**
 * @brief Encode data using COBS algorithm.
 *
 * Encodes the input buffer using Consistent Overhead Byte Stuffing,
 * eliminating all zero bytes from the payload.
 *
 * @param input Pointer to input data
 * @param input_len Length of input data
 * @param output Pointer to output buffer (must be at least jal_cobs_max_encoded_size(input_len))
 * @param output_capacity Capacity of the output buffer
 * @return Number of bytes written to output, or negative error code
 */
JAL_EXPORT int32_t jal_cobs_encode(
    const uint8_t* input,
    size_t input_len,
    uint8_t* output,
    size_t output_capacity
);

/**
 * @brief Decode COBS-encoded data in-place.
 *
 * Decodes the buffer in-place to minimize memory overhead.
 * The decoded data will always be smaller than or equal to the encoded data.
 *
 * @param buffer Buffer containing COBS-encoded data (will be modified in-place)
 * @param encoded_len Length of the encoded data
 * @return Result structure containing decoded length and error status
 */
JAL_EXPORT cobs_decode_result_t jal_cobs_decode_inplace(
    uint8_t* buffer,
    size_t encoded_len
);

// =============================================================================
// Packet framing API
// =============================================================================

/**
 * @brief Packet delimiter byte (zero byte marks end of COBS packet).
 */
#define JAL_PACKET_DELIMITER 0x00

/**
 * @brief Maximum payload size before COBS encoding.
 */
#define JAL_MAX_PAYLOAD_SIZE 1024

/**
 * @brief Maximum packet size after COBS encoding (including delimiter).
 */
#define JAL_MAX_PACKET_SIZE (JAL_MAX_PAYLOAD_SIZE + (JAL_MAX_PAYLOAD_SIZE / 254) + 2)

// =============================================================================
// Serial port handle (opaque type)
// =============================================================================

typedef struct jal_port_handle jal_port_handle_t;

// =============================================================================
// Callback types for async operations
// =============================================================================

/**
 * @brief Callback function type for receiving decoded packets.
 *
 * This callback is invoked from a background thread when a complete
 * COBS-decoded packet is received. Implementations must be thread-safe.
 *
 * @param context User-provided context pointer
 * @param data Pointer to decoded packet data (valid only during callback)
 * @param len Length of the decoded packet
 */
typedef void (*jal_packet_callback_t)(void* context, const uint8_t* data, size_t len);

/**
 * @brief Callback function type for error notifications.
 *
 * @param context User-provided context pointer
 * @param error Error code
 */
typedef void (*jal_error_callback_t)(void* context, jal_error_t error);

// =============================================================================
// Library lifecycle
// =============================================================================

/**
 * @brief Initialize the library.
 *
 * Must be called before any other library functions.
 *
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_init(void);

/**
 * @brief Cleanup library resources.
 *
 * Should be called when the library is no longer needed.
 */
JAL_EXPORT void jal_cleanup(void);

/**
 * @brief Get the library version string.
 *
 * @return Null-terminated version string
 */
JAL_EXPORT const char* jal_version(void);

// =============================================================================
// Memory management helpers (for Dart FFI NativeFinalizer)
// =============================================================================

/**
 * @brief Allocate memory that can be freed by jal_free.
 *
 * @param size Number of bytes to allocate
 * @return Pointer to allocated memory, or NULL on failure
 */
JAL_EXPORT void* jal_malloc(size_t size);

/**
 * @brief Free memory allocated by jal_malloc.
 *
 * @param ptr Pointer to free (safe to pass NULL)
 */
JAL_EXPORT void jal_free(void* ptr);

// =============================================================================
// Native callback registration for Dart NativeCallable.listener
// =============================================================================

/**
 * @brief Register a Dart-side packet callback.
 *
 * The callback will be invoked on receipt of complete COBS-decoded packets.
 * Uses NativeCallable.listener mechanism for safe cross-isolate communication.
 *
 * @param handle Port handle to register callback for
 * @param callback Dart NativeCallable function pointer
 * @param context User context passed to callback
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_register_packet_callback(
    jal_port_handle_t* handle,
    jal_packet_callback_t callback,
    void* context
);

/**
 * @brief Register a Dart-side error callback.
 *
 * @param handle Port handle to register callback for
 * @param callback Dart NativeCallable function pointer
 * @param context User context passed to callback
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_register_error_callback(
    jal_port_handle_t* handle,
    jal_error_callback_t callback,
    void* context
);

// =============================================================================
// Serial port configuration
// =============================================================================

/**
 * @brief Standard baud rates.
 */
typedef enum {
    JAL_BAUD_9600 = 9600,
    JAL_BAUD_19200 = 19200,
    JAL_BAUD_38400 = 38400,
    JAL_BAUD_57600 = 57600,
    JAL_BAUD_115200 = 115200,
    JAL_BAUD_230400 = 230400,
    JAL_BAUD_460800 = 460800,
    JAL_BAUD_921600 = 921600,
} jal_baud_rate_t;

/**
 * @brief Data bits per character.
 */
typedef enum {
    JAL_DATA_BITS_5 = 5,
    JAL_DATA_BITS_6 = 6,
    JAL_DATA_BITS_7 = 7,
    JAL_DATA_BITS_8 = 8,
} jal_data_bits_t;

/**
 * @brief Parity modes.
 */
typedef enum {
    JAL_PARITY_NONE = 0,
    JAL_PARITY_ODD = 1,
    JAL_PARITY_EVEN = 2,
    JAL_PARITY_MARK = 3,
    JAL_PARITY_SPACE = 4,
} jal_parity_t;

/**
 * @brief Stop bits.
 */
typedef enum {
    JAL_STOP_BITS_1 = 1,
    JAL_STOP_BITS_1_5 = 3,  // 1.5 stop bits (encoded as 3)
    JAL_STOP_BITS_2 = 2,
} jal_stop_bits_t;

/**
 * @brief Flow control modes.
 */
typedef enum {
    JAL_FLOW_NONE = 0,
    JAL_FLOW_HARDWARE = 1,  // RTS/CTS
    JAL_FLOW_SOFTWARE = 2,  // XON/XOFF
} jal_flow_control_t;

/**
 * @brief Serial port configuration structure.
 */
typedef struct {
    jal_baud_rate_t baud_rate;
    jal_data_bits_t data_bits;
    jal_parity_t parity;
    jal_stop_bits_t stop_bits;
    jal_flow_control_t flow_control;
} jal_port_config_t;

/**
 * @brief Get default port configuration (115200 8N1, no flow control).
 *
 * @return Default configuration structure
 */
JAL_EXPORT jal_port_config_t jal_default_config(void);

// =============================================================================
// Serial port enumeration (Desktop: Windows/macOS/Linux)
// =============================================================================

/**
 * @brief Serial port information structure.
 */
typedef struct {
    char* port_name;        // e.g., "COM3" or "/dev/ttyUSB0"
    char* description;      // Human-readable description
    char* manufacturer;     // Manufacturer name (may be NULL)
    char* serial_number;    // USB serial number (may be NULL)
    uint16_t vendor_id;     // USB VID (0 if not USB)
    uint16_t product_id;    // USB PID (0 if not USB)
} jal_port_info_t;

/**
 * @brief Port list structure (array of port info).
 */
typedef struct {
    jal_port_info_t* ports;
    size_t count;
} jal_port_list_t;

/**
 * @brief Enumerate available serial ports.
 *
 * Returns a list of all available serial ports on the system.
 * The returned list must be freed with jal_free_port_list().
 *
 * @return Port list structure, or NULL on failure
 */
JAL_EXPORT jal_port_list_t* jal_enumerate_ports(void);

/**
 * @brief Free a port list returned by jal_enumerate_ports().
 *
 * @param list Port list to free (safe to pass NULL)
 */
JAL_EXPORT void jal_free_port_list(jal_port_list_t* list);

// =============================================================================
// Serial port operations (Desktop: Windows/macOS/Linux)
// =============================================================================

/**
 * @brief Open a serial port.
 *
 * Opens the specified serial port with the given configuration.
 * On success, returns a handle that must be closed with jal_close_port().
 *
 * @param port_name Port name (e.g., "COM3" or "/dev/ttyUSB0")
 * @param config Port configuration (or NULL for defaults)
 * @return Port handle, or NULL on failure
 */
JAL_EXPORT jal_port_handle_t* jal_open_port(
    const char* port_name,
    const jal_port_config_t* config
);

/**
 * @brief Close a serial port.
 *
 * Stops any background polling thread and releases resources.
 * Safe to call with NULL.
 *
 * @param handle Port handle to close
 */
JAL_EXPORT void jal_close_port(jal_port_handle_t* handle);

/**
 * @brief Check if a port is open.
 *
 * @param handle Port handle
 * @return true if open, false otherwise
 */
JAL_EXPORT bool jal_is_port_open(jal_port_handle_t* handle);

/**
 * @brief Get the last error code for a port.
 *
 * @param handle Port handle
 * @return Last error code
 */
JAL_EXPORT jal_error_t jal_get_last_error(jal_port_handle_t* handle);

// =============================================================================
// Synchronous I/O (blocking)
// =============================================================================

/**
 * @brief Write raw bytes to the port (blocking).
 *
 * @param handle Port handle
 * @param data Data to write
 * @param len Length of data
 * @param timeout_ms Timeout in milliseconds (0 = infinite)
 * @return Number of bytes written, or negative error code
 */
JAL_EXPORT int32_t jal_write_raw(
    jal_port_handle_t* handle,
    const uint8_t* data,
    size_t len,
    uint32_t timeout_ms
);

/**
 * @brief Read raw bytes from the port (blocking).
 *
 * @param handle Port handle
 * @param buffer Buffer to read into
 * @param buffer_size Size of buffer
 * @param timeout_ms Timeout in milliseconds (0 = infinite)
 * @return Number of bytes read, or negative error code
 */
JAL_EXPORT int32_t jal_read_raw(
    jal_port_handle_t* handle,
    uint8_t* buffer,
    size_t buffer_size,
    uint32_t timeout_ms
);

// =============================================================================
// Packet-based I/O with COBS framing
// =============================================================================

/**
 * @brief Send a packet with COBS encoding (blocking).
 *
 * Encodes the payload using COBS and appends the delimiter byte.
 *
 * @param handle Port handle
 * @param payload Packet payload (before COBS encoding)
 * @param payload_len Length of payload
 * @param timeout_ms Timeout in milliseconds (0 = infinite)
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_send_packet(
    jal_port_handle_t* handle,
    const uint8_t* payload,
    size_t payload_len,
    uint32_t timeout_ms
);

/**
 * @brief Receive a packet with COBS decoding (blocking).
 *
 * Waits for a complete COBS-encoded packet and decodes it.
 *
 * @param handle Port handle
 * @param buffer Buffer to receive decoded payload
 * @param buffer_size Size of buffer
 * @param timeout_ms Timeout in milliseconds (0 = infinite)
 * @return Number of decoded bytes, or negative error code
 */
JAL_EXPORT int32_t jal_receive_packet(
    jal_port_handle_t* handle,
    uint8_t* buffer,
    size_t buffer_size,
    uint32_t timeout_ms
);

// =============================================================================
// Asynchronous I/O (background polling thread)
// =============================================================================

/**
 * @brief Start background packet reception.
 *
 * Spawns a background thread that continuously polls the serial port
 * for incoming COBS packets. When a complete packet is received, the
 * registered packet callback is invoked.
 *
 * This is designed for use with Dart's NativeCallable.listener to
 * safely deliver packets to the Dart isolate without blocking the UI.
 *
 * @param handle Port handle
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_start_async_receive(jal_port_handle_t* handle);

/**
 * @brief Stop background packet reception.
 *
 * Signals the background thread to stop and waits for it to exit.
 *
 * @param handle Port handle
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_stop_async_receive(jal_port_handle_t* handle);

/**
 * @brief Check if async receive is running.
 *
 * @param handle Port handle
 * @return true if running, false otherwise
 */
JAL_EXPORT bool jal_is_async_running(jal_port_handle_t* handle);

/**
 * @brief Send a packet asynchronously (non-blocking).
 *
 * Queues a packet for transmission. The packet is COBS-encoded and
 * sent by the background thread. This is safe to call from any thread.
 *
 * @param handle Port handle
 * @param payload Packet payload (copied internally)
 * @param payload_len Length of payload
 * @return JAL_OK on success, error code otherwise
 */
JAL_EXPORT jal_error_t jal_send_packet_async(
    jal_port_handle_t* handle,
    const uint8_t* payload,
    size_t payload_len
);

// =============================================================================
// Platform-specific: Android USB FD passthrough
// =============================================================================

#if defined(TARGET_OS_ANDROID) || defined(__ANDROID__)

/**
 * @brief Create a port handle from an Android USB file descriptor.
 *
 * On Android, standard C++ cannot directly access USB device nodes due to
 * SELinux restrictions. This function accepts a file descriptor obtained
 * via Android's UsbManager through a MethodChannel.
 *
 * Internally uses libusb_wrap_sys_device() to take over the USB connection.
 *
 * @param fd Unix file descriptor from UsbManager
 * @return Port handle, or NULL on failure
 */
JAL_EXPORT jal_port_handle_t* jal_android_create_from_fd(int fd);

#endif

// =============================================================================
// Platform-specific: iOS BLE interface
// =============================================================================

#if defined(TARGET_OS_IOS) || defined(__APPLE__)

/**
 * @brief Create a port handle for BLE communication (iOS only).
 *
 * On iOS, USB is blocked by MFi restrictions. This function creates
 * a handle for Bluetooth Low Energy communication with the Arduino.
 *
 * @param service_uuid UUID of the BLE service to connect to
 * @param characteristic_uuid UUID of the characteristic for data transfer
 * @return Port handle, or NULL on failure
 */
JAL_EXPORT jal_port_handle_t* jal_ios_create_ble(
    const char* service_uuid,
    const char* characteristic_uuid
);

#endif

#ifdef __cplusplus
}
#endif

#endif // JUST_ARDUINO_LINK_H
