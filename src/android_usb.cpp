/**
 * @file android_usb.cpp
 * @brief Android USB implementation using libusb with FD passthrough
 *
 * On Android, standard C++ cannot directly access USB device nodes due to
 * SELinux restrictions. This implementation:
 *
 * 1. Receives a file descriptor from Dart (obtained via Android's UsbManager
 *    through a MethodChannel)
 * 2. Uses libusb_wrap_sys_device() to take over the USB connection
 * 3. Sets LIBUSB_OPTION_WEAK_AUTHORITY to allow operation without root
 *
 * The FD passthrough flow:
 *   Dart -> MethodChannel -> Kotlin (UsbManager.openDevice()) -> FD
 *   FD -> Native C++ -> libusb_wrap_sys_device() -> USB I/O
 */

#if defined(__ANDROID__) || defined(TARGET_OS_ANDROID)

#include "just_arduino_link.h"
#include "cobs.h"
#include <cstdlib>
#include <cstring>
#include <atomic>
#include <mutex>
#include <queue>
#include <vector>
#include <thread>
#include <condition_variable>
#include <unistd.h>
#include <android/log.h>

// Conditionally include libusb if available
#ifdef HAVE_LIBUSB
#include <libusb.h>
#endif

#define LOG_TAG "JustArduinoLink"
#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)
#define LOGD(...) __android_log_print(ANDROID_LOG_DEBUG, LOG_TAG, __VA_ARGS__)

// =============================================================================
// Android-specific port handle extension
// =============================================================================

struct jal_android_port_data {
#ifdef HAVE_LIBUSB
    libusb_context* usb_ctx;
    libusb_device_handle* usb_handle;
#endif
    int raw_fd;              // Original FD from Android
    uint8_t endpoint_in;     // Bulk IN endpoint address
    uint8_t endpoint_out;    // Bulk OUT endpoint address
    int interface_num;       // USB interface number
    bool interface_claimed;  // Whether we've claimed the interface
};

// Forward declaration of the port handle struct from main implementation
struct jal_port_handle {
    // Port configuration
    jal_port_config_t config;
    char port_name[256];

    // Android-specific data
    jal_android_port_data android;

    // Callback registrations
    jal_packet_callback_t packet_callback;
    void* packet_context;
    jal_error_callback_t error_callback;
    void* error_context;

    // Receive buffer for accumulating COBS-encoded data
    uint8_t rx_buffer[JAL_MAX_PACKET_SIZE];
    size_t rx_len;

    // Transmit queue for async sends
    std::mutex tx_mutex;
    std::queue<std::vector<uint8_t>> tx_queue;
    std::condition_variable tx_cv;

    // Thread management
    std::thread worker_thread;
    std::atomic<bool> running;
    std::atomic<bool> should_stop;

    // Last error
    std::atomic<jal_error_t> last_error;
};

namespace {

#ifdef HAVE_LIBUSB
// Global libusb context for Android (initialized with weak authority)
std::atomic<libusb_context*> g_android_usb_ctx{nullptr};
std::mutex g_android_init_mutex;
bool g_android_initialized = false;

/**
 * @brief Initialize libusb for Android with weak authority mode.
 *
 * LIBUSB_OPTION_WEAK_AUTHORITY allows libusb to operate without
 * direct access to USB device nodes, relying instead on an already-open
 * file descriptor provided by the system.
 */
static jal_error_t init_android_libusb() {
    std::lock_guard<std::mutex> lock(g_android_init_mutex);
    
    if (g_android_initialized) {
        return JAL_OK;
    }

    // Set weak authority option BEFORE initializing
    int rc = libusb_set_option(nullptr, LIBUSB_OPTION_WEAK_AUTHORITY);
    if (rc != LIBUSB_SUCCESS && rc != LIBUSB_ERROR_NOT_SUPPORTED) {
        LOGE("Failed to set LIBUSB_OPTION_WEAK_AUTHORITY: %s", 
             libusb_error_name(rc));
        return JAL_ERR_UNKNOWN;
    }

    libusb_context* ctx = nullptr;
    rc = libusb_init(&ctx);
    if (rc != LIBUSB_SUCCESS) {
        LOGE("libusb_init failed: %s", libusb_error_name(rc));
        return JAL_ERR_UNKNOWN;
    }

    g_android_usb_ctx.store(ctx);
    g_android_initialized = true;
    LOGI("libusb initialized with weak authority for Android");
    
    return JAL_OK;
}

/**
 * @brief Cleanup Android libusb context.
 */
static void cleanup_android_libusb() {
    std::lock_guard<std::mutex> lock(g_android_init_mutex);
    
    libusb_context* ctx = g_android_usb_ctx.exchange(nullptr);
    if (ctx != nullptr) {
        libusb_exit(ctx);
    }
    g_android_initialized = false;
}

/**
 * @brief Find CDC-ACM bulk endpoints.
 *
 * Arduino boards typically present as CDC-ACM devices with:
 * - Interface 0: Communications class
 * - Interface 1: Data class with bulk IN/OUT endpoints
 */
static bool find_cdc_endpoints(libusb_device_handle* handle,
                               uint8_t* endpoint_in,
                               uint8_t* endpoint_out,
                               int* interface_num) {
    libusb_device* dev = libusb_get_device(handle);
    struct libusb_config_descriptor* config;
    
    if (libusb_get_active_config_descriptor(dev, &config) != LIBUSB_SUCCESS) {
        LOGE("Failed to get config descriptor");
        return false;
    }

    bool found = false;
    
    // Search for CDC Data interface (usually interface 1)
    for (int i = 0; i < config->bNumInterfaces; i++) {
        const struct libusb_interface* iface = &config->interface[i];
        
        for (int j = 0; j < iface->num_altsetting; j++) {
            const struct libusb_interface_descriptor* desc = &iface->altsetting[j];
            
            // CDC Data class = 0x0A
            if (desc->bInterfaceClass == 0x0A || 
                desc->bInterfaceClass == 0xFF) {  // Vendor-specific also ok
                
                for (int k = 0; k < desc->bNumEndpoints; k++) {
                    const struct libusb_endpoint_descriptor* ep = &desc->endpoint[k];
                    
                    if ((ep->bmAttributes & 0x03) == LIBUSB_TRANSFER_TYPE_BULK) {
                        if (ep->bEndpointAddress & 0x80) {
                            *endpoint_in = ep->bEndpointAddress;
                            LOGD("Found bulk IN endpoint: 0x%02x", *endpoint_in);
                        } else {
                            *endpoint_out = ep->bEndpointAddress;
                            LOGD("Found bulk OUT endpoint: 0x%02x", *endpoint_out);
                        }
                    }
                }
                
                if (*endpoint_in && *endpoint_out) {
                    *interface_num = desc->bInterfaceNumber;
                    found = true;
                    break;
                }
            }
        }
        if (found) break;
    }
    
    libusb_free_config_descriptor(config);
    return found;
}
#endif // HAVE_LIBUSB

} // anonymous namespace

extern "C" {

/**
 * @brief Create a port handle from an Android USB file descriptor.
 *
 * This function accepts a file descriptor obtained via Android's UsbManager
 * through a MethodChannel. The FD is wrapped using libusb_wrap_sys_device()
 * to enable USB I/O through libusb.
 *
 * @param fd Unix file descriptor from UsbManager.openDevice()
 * @return Port handle, or NULL on failure
 */
JAL_EXPORT jal_port_handle_t* jal_android_create_from_fd(int fd) {
#ifdef HAVE_LIBUSB
    LOGI("Creating port handle from FD: %d", fd);
    
    // Initialize libusb if needed
    jal_error_t init_result = init_android_libusb();
    if (init_result != JAL_OK) {
        LOGE("Failed to initialize libusb");
        return nullptr;
    }
    
    libusb_context* ctx = g_android_usb_ctx.load();
    if (ctx == nullptr) {
        LOGE("libusb context is null");
        return nullptr;
    }
    
    // Wrap the system file descriptor
    // This is the key function for Android USB access without root
    libusb_device_handle* usb_handle = nullptr;
    int rc = libusb_wrap_sys_device(ctx, (intptr_t)fd, &usb_handle);
    
    if (rc != LIBUSB_SUCCESS || usb_handle == nullptr) {
        LOGE("libusb_wrap_sys_device failed: %s", libusb_error_name(rc));
        return nullptr;
    }
    
    LOGI("Successfully wrapped FD with libusb");
    
    // Allocate port handle
    jal_port_handle_t* handle = new (std::nothrow) jal_port_handle();
    if (handle == nullptr) {
        libusb_close(usb_handle);
        return nullptr;
    }
    
    // Initialize Android-specific data
    handle->android.usb_ctx = ctx;
    handle->android.usb_handle = usb_handle;
    handle->android.raw_fd = fd;
    handle->android.endpoint_in = 0;
    handle->android.endpoint_out = 0;
    handle->android.interface_num = -1;
    handle->android.interface_claimed = false;
    
    // Find CDC-ACM endpoints
    if (!find_cdc_endpoints(usb_handle,
                           &handle->android.endpoint_in,
                           &handle->android.endpoint_out,
                           &handle->android.interface_num)) {
        LOGE("Failed to find CDC endpoints");
        libusb_close(usb_handle);
        delete handle;
        return nullptr;
    }
    
    // Claim the interface
    rc = libusb_claim_interface(usb_handle, handle->android.interface_num);
    if (rc != LIBUSB_SUCCESS) {
        LOGE("Failed to claim interface %d: %s", 
             handle->android.interface_num, libusb_error_name(rc));
        libusb_close(usb_handle);
        delete handle;
        return nullptr;
    }
    handle->android.interface_claimed = true;
    
    // Store port name for identification
    snprintf(handle->port_name, sizeof(handle->port_name), "android:fd:%d", fd);
    handle->config = jal_default_config();
    
    LOGI("Android USB port created successfully: %s", handle->port_name);
    return handle;

#else
    // libusb not available
    LOGE("libusb not available - cannot create port from FD");
    (void)fd;
    return nullptr;
#endif // HAVE_LIBUSB
}

/**
 * @brief Close an Android USB port handle.
 *
 * Releases the USB interface, closes the libusb handle, but does NOT
 * close the original FD (that's owned by the Java layer).
 */
JAL_EXPORT void jal_android_close_port(jal_port_handle_t* handle) {
    if (handle == nullptr) return;
    
#ifdef HAVE_LIBUSB
    LOGI("Closing Android USB port");
    
    // Stop async if running
    if (handle->running.load()) {
        handle->should_stop.store(true);
        handle->tx_cv.notify_all();
        if (handle->worker_thread.joinable()) {
            handle->worker_thread.join();
        }
    }
    
    // Release interface
    if (handle->android.interface_claimed && handle->android.usb_handle) {
        libusb_release_interface(handle->android.usb_handle, 
                                 handle->android.interface_num);
    }
    
    // Close libusb handle (does NOT close the underlying FD)
    if (handle->android.usb_handle) {
        libusb_close(handle->android.usb_handle);
    }
    
    // Note: We do NOT close raw_fd - that's owned by the Java layer
#endif
    
    delete handle;
}

/**
 * @brief Write data via Android USB.
 */
JAL_EXPORT int32_t jal_android_write(
    jal_port_handle_t* handle,
    const uint8_t* data,
    size_t len,
    uint32_t timeout_ms
) {
#ifdef HAVE_LIBUSB
    if (handle == nullptr || data == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (handle->android.usb_handle == nullptr) {
        return JAL_ERR_PORT_CLOSED;
    }
    
    int transferred = 0;
    int rc = libusb_bulk_transfer(
        handle->android.usb_handle,
        handle->android.endpoint_out,
        const_cast<uint8_t*>(data),
        static_cast<int>(len),
        &transferred,
        timeout_ms > 0 ? timeout_ms : 1000
    );
    
    if (rc != LIBUSB_SUCCESS && rc != LIBUSB_ERROR_TIMEOUT) {
        LOGE("USB write failed: %s", libusb_error_name(rc));
        handle->last_error.store(JAL_ERR_WRITE_FAILED);
        return JAL_ERR_WRITE_FAILED;
    }
    
    return transferred;
#else
    (void)handle; (void)data; (void)len; (void)timeout_ms;
    return JAL_ERR_UNKNOWN;
#endif
}

/**
 * @brief Read data via Android USB.
 */
JAL_EXPORT int32_t jal_android_read(
    jal_port_handle_t* handle,
    uint8_t* buffer,
    size_t buffer_size,
    uint32_t timeout_ms
) {
#ifdef HAVE_LIBUSB
    if (handle == nullptr || buffer == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (handle->android.usb_handle == nullptr) {
        return JAL_ERR_PORT_CLOSED;
    }
    
    int transferred = 0;
    int rc = libusb_bulk_transfer(
        handle->android.usb_handle,
        handle->android.endpoint_in,
        buffer,
        static_cast<int>(buffer_size),
        &transferred,
        timeout_ms > 0 ? timeout_ms : 100
    );
    
    if (rc == LIBUSB_ERROR_TIMEOUT) {
        return 0;  // Timeout is not an error for read
    }
    
    if (rc != LIBUSB_SUCCESS) {
        LOGE("USB read failed: %s", libusb_error_name(rc));
        handle->last_error.store(JAL_ERR_READ_FAILED);
        return JAL_ERR_READ_FAILED;
    }
    
    return transferred;
#else
    (void)handle; (void)buffer; (void)buffer_size; (void)timeout_ms;
    return JAL_ERR_UNKNOWN;
#endif
}

/**
 * @brief Set line coding for CDC-ACM device.
 *
 * This configures baud rate, data bits, stop bits, and parity
 * on the Arduino's USB-serial converter.
 */
JAL_EXPORT jal_error_t jal_android_set_line_coding(
    jal_port_handle_t* handle,
    const jal_port_config_t* config
) {
#ifdef HAVE_LIBUSB
    if (handle == nullptr || config == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (handle->android.usb_handle == nullptr) {
        return JAL_ERR_PORT_CLOSED;
    }
    
    // CDC SET_LINE_CODING: dwDTERate (4), bCharFormat (1), bParityType (1), bDataBits (1)
    uint8_t line_coding[7];
    
    // Baud rate (little-endian)
    line_coding[0] = (config->baud_rate) & 0xFF;
    line_coding[1] = (config->baud_rate >> 8) & 0xFF;
    line_coding[2] = (config->baud_rate >> 16) & 0xFF;
    line_coding[3] = (config->baud_rate >> 24) & 0xFF;
    
    // Stop bits: 0 = 1 bit, 1 = 1.5 bits, 2 = 2 bits
    line_coding[4] = (config->stop_bits == JAL_STOP_BITS_2) ? 2 : 
                     (config->stop_bits == JAL_STOP_BITS_1_5) ? 1 : 0;
    
    // Parity: 0 = None, 1 = Odd, 2 = Even, 3 = Mark, 4 = Space
    line_coding[5] = static_cast<uint8_t>(config->parity);
    
    // Data bits
    line_coding[6] = static_cast<uint8_t>(config->data_bits);
    
    // CDC SET_LINE_CODING request
    int rc = libusb_control_transfer(
        handle->android.usb_handle,
        0x21,  // bmRequestType: Class, Interface, Host-to-Device
        0x20,  // bRequest: SET_LINE_CODING
        0,     // wValue
        0,     // wIndex: Interface number
        line_coding,
        sizeof(line_coding),
        1000   // Timeout
    );
    
    if (rc < 0) {
        LOGE("SET_LINE_CODING failed: %s", libusb_error_name(rc));
        return JAL_ERR_UNKNOWN;
    }
    
    handle->config = *config;
    LOGI("Line coding set: %d baud, %d data bits", 
         config->baud_rate, config->data_bits);
    
    return JAL_OK;
#else
    (void)handle; (void)config;
    return JAL_ERR_UNKNOWN;
#endif
}

/**
 * @brief Set DTR (Data Terminal Ready) signal.
 */
JAL_EXPORT jal_error_t jal_android_set_dtr(jal_port_handle_t* handle, bool enabled) {
#ifdef HAVE_LIBUSB
    if (handle == nullptr || handle->android.usb_handle == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    
    // CDC SET_CONTROL_LINE_STATE
    uint16_t value = enabled ? 0x01 : 0x00;  // DTR
    
    int rc = libusb_control_transfer(
        handle->android.usb_handle,
        0x21,  // bmRequestType
        0x22,  // bRequest: SET_CONTROL_LINE_STATE
        value,
        0,     // wIndex
        nullptr,
        0,
        1000
    );
    
    return (rc >= 0) ? JAL_OK : JAL_ERR_UNKNOWN;
#else
    (void)handle; (void)enabled;
    return JAL_ERR_UNKNOWN;
#endif
}

/**
 * @brief Set RTS (Request To Send) signal.
 */
JAL_EXPORT jal_error_t jal_android_set_rts(jal_port_handle_t* handle, bool enabled) {
#ifdef HAVE_LIBUSB
    if (handle == nullptr || handle->android.usb_handle == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    
    // CDC SET_CONTROL_LINE_STATE
    uint16_t value = enabled ? 0x02 : 0x00;  // RTS
    
    int rc = libusb_control_transfer(
        handle->android.usb_handle,
        0x21,
        0x22,
        value,
        0,
        nullptr,
        0,
        1000
    );
    
    return (rc >= 0) ? JAL_OK : JAL_ERR_UNKNOWN;
#else
    (void)handle; (void)enabled;
    return JAL_ERR_UNKNOWN;
#endif
}

} // extern "C"

#endif // __ANDROID__
