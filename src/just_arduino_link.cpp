/**
 * @file just_arduino_link.cpp
 * @brief Main implementation file for Just Arduino Link
 *
 * Implements the core library functionality including:
 * - Library lifecycle management
 * - Memory allocation helpers for Dart FFI
 * - Callback registration for async communication
 * - Serial port operations (desktop platforms)
 * - Background thread management
 */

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

#if defined(_WIN32)
    #include <windows.h>
    #include <setupapi.h>
    #include <devguid.h>
    #include <regstr.h>
    #pragma comment(lib, "advapi32.lib")
    #pragma comment(lib, "setupapi.lib")
#else
    #include <pthread.h>
    #include <unistd.h>
    #include <fcntl.h>
    #include <termios.h>
    #include <sys/ioctl.h>
    #include <dirent.h>
    #include <sys/stat.h>
#endif

// =============================================================================
// Version information
// =============================================================================

#define JAL_VERSION_MAJOR 0
#define JAL_VERSION_MINOR 1
#define JAL_VERSION_PATCH 0
#define JAL_VERSION_STRING "0.1.0"

// =============================================================================
// Internal state
// =============================================================================

namespace {

std::atomic<bool> g_initialized{false};

} // anonymous namespace

// =============================================================================
// Port handle structure (internal definition)
// =============================================================================

struct jal_port_handle {
    // Port configuration
    jal_port_config_t config;
    char port_name[256];
    
    // Platform-specific handle
#if defined(_WIN32)
    HANDLE serial_handle;
#else
    int fd;  // File descriptor for POSIX
#endif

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
    
    // Constructor
    jal_port_handle() :
        packet_callback(nullptr),
        packet_context(nullptr),
        error_callback(nullptr),
        error_context(nullptr),
        rx_len(0),
        running(false),
        should_stop(false),
        last_error(JAL_OK)
    {
#if defined(_WIN32)
        serial_handle = INVALID_HANDLE_VALUE;
#else
        fd = -1;
#endif
        std::memset(port_name, 0, sizeof(port_name));
        std::memset(rx_buffer, 0, sizeof(rx_buffer));
        config = jal_default_config();
    }
};

// =============================================================================
// Library lifecycle implementation
// =============================================================================

extern "C" {

JAL_EXPORT jal_error_t jal_init(void) {
    bool expected = false;
    if (!g_initialized.compare_exchange_strong(expected, true)) {
        // Already initialized, that's fine
        return JAL_OK;
    }

    // Platform-specific initialization would go here
    return JAL_OK;
}

JAL_EXPORT void jal_cleanup(void) {
    bool expected = true;
    if (!g_initialized.compare_exchange_strong(expected, false)) {
        // Not initialized, nothing to clean up
        return;
    }
}

JAL_EXPORT const char* jal_version(void) {
    return JAL_VERSION_STRING;
}

// =============================================================================
// Memory management implementation
// =============================================================================

JAL_EXPORT void* jal_malloc(size_t size) {
    if (size == 0) {
        return nullptr;
    }
    return std::malloc(size);
}

JAL_EXPORT void jal_free(void* ptr) {
    if (ptr != nullptr) {
        std::free(ptr);
    }
}

// =============================================================================
// Default configuration
// =============================================================================

JAL_EXPORT jal_port_config_t jal_default_config(void) {
    jal_port_config_t config;
    config.baud_rate = JAL_BAUD_115200;
    config.data_bits = JAL_DATA_BITS_8;
    config.parity = JAL_PARITY_NONE;
    config.stop_bits = JAL_STOP_BITS_1;
    config.flow_control = JAL_FLOW_NONE;
    return config;
}

// =============================================================================
// Callback registration implementation
// =============================================================================

JAL_EXPORT jal_error_t jal_register_packet_callback(
    jal_port_handle_t* handle,
    jal_packet_callback_t callback,
    void* context
) {
    if (handle == nullptr) {
        return JAL_ERR_NULL_PTR;
    }

    handle->packet_callback = callback;
    handle->packet_context = context;

    return JAL_OK;
}

JAL_EXPORT jal_error_t jal_register_error_callback(
    jal_port_handle_t* handle,
    jal_error_callback_t callback,
    void* context
) {
    if (handle == nullptr) {
        return JAL_ERR_NULL_PTR;
    }

    handle->error_callback = callback;
    handle->error_context = context;

    return JAL_OK;
}

// =============================================================================
// Internal helper: Process received byte
// =============================================================================

static void process_rx_byte(jal_port_handle_t* handle, uint8_t byte) {
    if (byte == JAL_PACKET_DELIMITER) {
        // End of packet - decode and dispatch
        if (handle->rx_len > 0) {
            cobs_decode_result_t result = jal_cobs_decode_inplace(
                handle->rx_buffer,
                handle->rx_len
            );

            if (result.error == JAL_OK && handle->packet_callback != nullptr) {
                handle->packet_callback(
                    handle->packet_context,
                    handle->rx_buffer,
                    result.decoded_len
                );
            } else if (result.error != JAL_OK && handle->error_callback != nullptr) {
                handle->error_callback(handle->error_context, result.error);
            }
        }
        handle->rx_len = 0;
    } else {
        if (handle->rx_len < sizeof(handle->rx_buffer)) {
            handle->rx_buffer[handle->rx_len++] = byte;
        } else {
            handle->rx_len = 0;
            if (handle->error_callback != nullptr) {
                handle->error_callback(handle->error_context, JAL_ERR_BUFFER_OVERFLOW);
            }
        }
    }
}

// =============================================================================
// Port enumeration (Desktop platforms)
// =============================================================================

JAL_EXPORT jal_port_list_t* jal_enumerate_ports(void) {
    jal_port_list_t* list = static_cast<jal_port_list_t*>(
        std::malloc(sizeof(jal_port_list_t))
    );
    if (!list) return nullptr;
    
    list->ports = nullptr;
    list->count = 0;
    
    std::vector<jal_port_info_t> found_ports;

#if defined(_WIN32)
    // Windows: Use SetupAPI to enumerate COM ports with VID/PID
    HDEVINFO deviceInfoSet = SetupDiGetClassDevsA(
        &GUID_DEVCLASS_PORTS, nullptr, nullptr, 
        DIGCF_PRESENT
    );
    
    if (deviceInfoSet != INVALID_HANDLE_VALUE) {
        SP_DEVINFO_DATA deviceInfoData;
        deviceInfoData.cbSize = sizeof(SP_DEVINFO_DATA);
        DWORD deviceIndex = 0;
        
        while (SetupDiEnumDeviceInfo(deviceInfoSet, deviceIndex, &deviceInfoData)) {
            deviceIndex++;
            
            // Get port name from registry
            HKEY hDeviceKey = SetupDiOpenDevRegKey(
                deviceInfoSet, &deviceInfoData,
                DICS_FLAG_GLOBAL, 0, DIREG_DEV, KEY_READ
            );
            
            if (hDeviceKey == INVALID_HANDLE_VALUE) continue;
            
            char portName[256] = {0};
            DWORD portNameSize = sizeof(portName);
            DWORD type;
            
            if (RegQueryValueExA(hDeviceKey, "PortName", nullptr, &type,
                                reinterpret_cast<LPBYTE>(portName), &portNameSize) != ERROR_SUCCESS ||
                strncmp(portName, "COM", 3) != 0) {
                RegCloseKey(hDeviceKey);
                continue;
            }
            RegCloseKey(hDeviceKey);
            
            // Get friendly name (description)
            char friendlyName[256] = {0};
            DWORD friendlyNameSize = sizeof(friendlyName);
            SetupDiGetDeviceRegistryPropertyA(
                deviceInfoSet, &deviceInfoData,
                SPDRP_FRIENDLYNAME, nullptr,
                reinterpret_cast<PBYTE>(friendlyName), friendlyNameSize, nullptr
            );
            
            // Get manufacturer
            char manufacturer[256] = {0};
            DWORD manufacturerSize = sizeof(manufacturer);
            SetupDiGetDeviceRegistryPropertyA(
                deviceInfoSet, &deviceInfoData,
                SPDRP_MFG, nullptr,
                reinterpret_cast<PBYTE>(manufacturer), manufacturerSize, nullptr
            );
            
            // Get hardware ID to extract VID/PID
            char hardwareId[512] = {0};
            DWORD hardwareIdSize = sizeof(hardwareId);
            DWORD vid = 0, pid = 0;
            
            if (SetupDiGetDeviceRegistryPropertyA(
                    deviceInfoSet, &deviceInfoData,
                    SPDRP_HARDWAREID, nullptr,
                    reinterpret_cast<PBYTE>(hardwareId), hardwareIdSize, nullptr)) {
                // Parse VID and PID from hardware ID string like "USB\\VID_2341&PID_0043"
                char* vidPtr = strstr(hardwareId, "VID_");
                char* pidPtr = strstr(hardwareId, "PID_");
                if (vidPtr) vid = strtoul(vidPtr + 4, nullptr, 16);
                if (pidPtr) pid = strtoul(pidPtr + 4, nullptr, 16);
            }
            
            jal_port_info_t info = {};
            info.port_name = strdup(portName);
            info.description = strlen(friendlyName) > 0 ? strdup(friendlyName) : nullptr;
            info.manufacturer = strlen(manufacturer) > 0 ? strdup(manufacturer) : nullptr;
            info.serial_number = nullptr;
            info.vendor_id = vid;
            info.product_id = pid;
            found_ports.push_back(info);
        }
        
        SetupDiDestroyDeviceInfoList(deviceInfoSet);
    }
#elif defined(__APPLE__)
    // macOS: Look for /dev/cu.* devices
    DIR* dir = opendir("/dev");
    if (dir) {
        struct dirent* entry;
        while ((entry = readdir(dir)) != nullptr) {
            if (strncmp(entry->d_name, "cu.", 3) == 0) {
                char path[512];
                snprintf(path, sizeof(path), "/dev/%s", entry->d_name);
                
                jal_port_info_t info = {};
                info.port_name = strdup(path);
                info.description = strdup(entry->d_name);
                info.manufacturer = nullptr;
                info.serial_number = nullptr;
                info.vendor_id = 0;
                info.product_id = 0;
                found_ports.push_back(info);
            }
        }
        closedir(dir);
    }
#else
    // Linux: Look for /dev/ttyUSB* and /dev/ttyACM* devices
    const char* prefixes[] = {"ttyUSB", "ttyACM", "ttyS"};
    DIR* dir = opendir("/dev");
    if (dir) {
        struct dirent* entry;
        while ((entry = readdir(dir)) != nullptr) {
            for (const char* prefix : prefixes) {
                if (strncmp(entry->d_name, prefix, strlen(prefix)) == 0) {
                    char path[512];
                    snprintf(path, sizeof(path), "/dev/%s", entry->d_name);
                    
                    jal_port_info_t info = {};
                    info.port_name = strdup(path);
                    info.description = strdup(entry->d_name);
                    info.manufacturer = nullptr;
                    info.serial_number = nullptr;
                    info.vendor_id = 0;
                    info.product_id = 0;
                    found_ports.push_back(info);
                    break;
                }
            }
        }
        closedir(dir);
    }
#endif

    if (!found_ports.empty()) {
        list->count = found_ports.size();
        list->ports = static_cast<jal_port_info_t*>(
            std::malloc(sizeof(jal_port_info_t) * list->count)
        );
        if (list->ports) {
            std::memcpy(list->ports, found_ports.data(), 
                       sizeof(jal_port_info_t) * list->count);
        }
    }

    return list;
}

JAL_EXPORT void jal_free_port_list(jal_port_list_t* list) {
    if (list == nullptr) return;
    
    if (list->ports) {
        for (size_t i = 0; i < list->count; i++) {
            std::free(list->ports[i].port_name);
            std::free(list->ports[i].description);
            std::free(list->ports[i].manufacturer);
            std::free(list->ports[i].serial_number);
        }
        std::free(list->ports);
    }
    std::free(list);
}

// =============================================================================
// Serial port operations (Desktop platforms)
// =============================================================================

JAL_EXPORT jal_port_handle_t* jal_open_port(
    const char* port_name,
    const jal_port_config_t* config
) {
    if (port_name == nullptr) {
        return nullptr;
    }

    jal_port_handle_t* handle = new (std::nothrow) jal_port_handle();
    if (!handle) return nullptr;

    strncpy(handle->port_name, port_name, sizeof(handle->port_name) - 1);
    if (config) {
        handle->config = *config;
    }

#if defined(_WIN32)
    // Windows: Open COM port
    handle->serial_handle = CreateFileA(
        port_name,
        GENERIC_READ | GENERIC_WRITE,
        0,
        nullptr,
        OPEN_EXISTING,
        FILE_ATTRIBUTE_NORMAL,
        nullptr
    );

    if (handle->serial_handle == INVALID_HANDLE_VALUE) {
        DWORD error = GetLastError();
        handle->last_error = (error == ERROR_FILE_NOT_FOUND) 
            ? JAL_ERR_PORT_NOT_FOUND 
            : JAL_ERR_PORT_OPEN_FAILED;
        delete handle;
        return nullptr;
    }

    // Configure port
    DCB dcb = {};
    dcb.DCBlength = sizeof(dcb);
    if (!GetCommState(handle->serial_handle, &dcb)) {
        CloseHandle(handle->serial_handle);
        delete handle;
        return nullptr;
    }

    dcb.BaudRate = handle->config.baud_rate;
    dcb.ByteSize = handle->config.data_bits;
    dcb.StopBits = (handle->config.stop_bits == JAL_STOP_BITS_2) ? TWOSTOPBITS : ONESTOPBIT;
    dcb.Parity = handle->config.parity;
    dcb.fBinary = TRUE;
    dcb.fDtrControl = DTR_CONTROL_ENABLE;
    dcb.fRtsControl = (handle->config.flow_control == JAL_FLOW_HARDWARE) 
        ? RTS_CONTROL_HANDSHAKE : RTS_CONTROL_ENABLE;
    dcb.fOutxCtsFlow = (handle->config.flow_control == JAL_FLOW_HARDWARE);
    dcb.fOutX = (handle->config.flow_control == JAL_FLOW_SOFTWARE);
    dcb.fInX = (handle->config.flow_control == JAL_FLOW_SOFTWARE);

    if (!SetCommState(handle->serial_handle, &dcb)) {
        CloseHandle(handle->serial_handle);
        delete handle;
        return nullptr;
    }

    // Set timeouts
    COMMTIMEOUTS timeouts = {};
    timeouts.ReadIntervalTimeout = 10;
    timeouts.ReadTotalTimeoutMultiplier = 0;
    timeouts.ReadTotalTimeoutConstant = 100;
    timeouts.WriteTotalTimeoutMultiplier = 0;
    timeouts.WriteTotalTimeoutConstant = 100;
    SetCommTimeouts(handle->serial_handle, &timeouts);

#else
    // POSIX: Open serial port
    handle->fd = open(port_name, O_RDWR | O_NOCTTY | O_NONBLOCK);
    if (handle->fd < 0) {
        handle->last_error = JAL_ERR_PORT_OPEN_FAILED;
        delete handle;
        return nullptr;
    }

    // Configure port using termios
    struct termios tty;
    if (tcgetattr(handle->fd, &tty) != 0) {
        close(handle->fd);
        delete handle;
        return nullptr;
    }

    // Set baud rate
    speed_t baud;
    switch (handle->config.baud_rate) {
        case 9600:   baud = B9600;   break;
        case 19200:  baud = B19200;  break;
        case 38400:  baud = B38400;  break;
        case 57600:  baud = B57600;  break;
        case 115200: baud = B115200; break;
        case 230400: baud = B230400; break;
#ifdef B460800
        case 460800: baud = B460800; break;
#endif
#ifdef B921600
        case 921600: baud = B921600; break;
#endif
        default:     baud = B115200; break;
    }
    cfsetispeed(&tty, baud);
    cfsetospeed(&tty, baud);

    // Configure 8N1
    tty.c_cflag &= ~PARENB;  // No parity
    tty.c_cflag &= ~CSTOPB;  // 1 stop bit
    tty.c_cflag &= ~CSIZE;
    tty.c_cflag |= CS8;      // 8 data bits
    tty.c_cflag &= ~CRTSCTS; // No hardware flow control
    tty.c_cflag |= CREAD | CLOCAL;

    // Raw input
    tty.c_lflag &= ~(ICANON | ECHO | ECHOE | ISIG);
    tty.c_iflag &= ~(IXON | IXOFF | IXANY);
    tty.c_iflag &= ~(IGNBRK | BRKINT | PARMRK | ISTRIP | INLCR | IGNCR | ICRNL);

    // Raw output
    tty.c_oflag &= ~OPOST;
    tty.c_oflag &= ~ONLCR;

    // Non-blocking read
    tty.c_cc[VMIN] = 0;
    tty.c_cc[VTIME] = 1;

    if (tcsetattr(handle->fd, TCSANOW, &tty) != 0) {
        close(handle->fd);
        delete handle;
        return nullptr;
    }

    // Clear non-blocking for normal operation
    int flags = fcntl(handle->fd, F_GETFL, 0);
    fcntl(handle->fd, F_SETFL, flags & ~O_NONBLOCK);
#endif

    return handle;
}

JAL_EXPORT void jal_close_port(jal_port_handle_t* handle) {
    if (handle == nullptr) return;

    // Stop async receive if running
    jal_stop_async_receive(handle);

#if defined(_WIN32)
    if (handle->serial_handle != INVALID_HANDLE_VALUE) {
        CloseHandle(handle->serial_handle);
        handle->serial_handle = INVALID_HANDLE_VALUE;
    }
#else
    if (handle->fd >= 0) {
        close(handle->fd);
        handle->fd = -1;
    }
#endif

    delete handle;
}

JAL_EXPORT bool jal_is_port_open(jal_port_handle_t* handle) {
    if (handle == nullptr) return false;
#if defined(_WIN32)
    return handle->serial_handle != INVALID_HANDLE_VALUE;
#else
    return handle->fd >= 0;
#endif
}

JAL_EXPORT jal_error_t jal_get_last_error(jal_port_handle_t* handle) {
    if (handle == nullptr) return JAL_ERR_NULL_PTR;
    return handle->last_error.load();
}

// =============================================================================
// Synchronous I/O
// =============================================================================

JAL_EXPORT int32_t jal_write_raw(
    jal_port_handle_t* handle,
    const uint8_t* data,
    size_t len,
    uint32_t timeout_ms
) {
    if (handle == nullptr || data == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (!jal_is_port_open(handle)) {
        return JAL_ERR_PORT_CLOSED;
    }

#if defined(_WIN32)
    DWORD bytes_written = 0;
    if (!WriteFile(handle->serial_handle, data, static_cast<DWORD>(len), 
                   &bytes_written, nullptr)) {
        handle->last_error = JAL_ERR_WRITE_FAILED;
        return JAL_ERR_WRITE_FAILED;
    }
    return static_cast<int32_t>(bytes_written);
#else
    ssize_t result = write(handle->fd, data, len);
    if (result < 0) {
        handle->last_error = JAL_ERR_WRITE_FAILED;
        return JAL_ERR_WRITE_FAILED;
    }
    return static_cast<int32_t>(result);
#endif
    (void)timeout_ms; // TODO: Implement timeout
}

JAL_EXPORT int32_t jal_read_raw(
    jal_port_handle_t* handle,
    uint8_t* buffer,
    size_t buffer_size,
    uint32_t timeout_ms
) {
    if (handle == nullptr || buffer == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (!jal_is_port_open(handle)) {
        return JAL_ERR_PORT_CLOSED;
    }

#if defined(_WIN32)
    DWORD bytes_read = 0;
    if (!ReadFile(handle->serial_handle, buffer, 
                  static_cast<DWORD>(buffer_size), &bytes_read, nullptr)) {
        handle->last_error = JAL_ERR_READ_FAILED;
        return JAL_ERR_READ_FAILED;
    }
    return static_cast<int32_t>(bytes_read);
#else
    ssize_t result = read(handle->fd, buffer, buffer_size);
    if (result < 0) {
        handle->last_error = JAL_ERR_READ_FAILED;
        return JAL_ERR_READ_FAILED;
    }
    return static_cast<int32_t>(result);
#endif
    (void)timeout_ms; // TODO: Implement timeout
}

// =============================================================================
// Packet-based I/O
// =============================================================================

JAL_EXPORT jal_error_t jal_send_packet(
    jal_port_handle_t* handle,
    const uint8_t* payload,
    size_t payload_len,
    uint32_t timeout_ms
) {
    if (handle == nullptr || payload == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (payload_len > JAL_MAX_PAYLOAD_SIZE) {
        return JAL_ERR_BUFFER_OVERFLOW;
    }

    // Encode with COBS
    uint8_t encoded[JAL_MAX_PACKET_SIZE];
    int32_t encoded_len = jal_cobs_encode(payload, payload_len, 
                                          encoded, sizeof(encoded));
    if (encoded_len < 0) {
        return static_cast<jal_error_t>(encoded_len);
    }

    // Append delimiter
    encoded[encoded_len++] = JAL_PACKET_DELIMITER;

    // Send
    int32_t written = jal_write_raw(handle, encoded, encoded_len, timeout_ms);
    if (written < 0) {
        return static_cast<jal_error_t>(written);
    }
    if (written != encoded_len) {
        return JAL_ERR_WRITE_FAILED;
    }

    return JAL_OK;
}

JAL_EXPORT int32_t jal_receive_packet(
    jal_port_handle_t* handle,
    uint8_t* buffer,
    size_t buffer_size,
    uint32_t timeout_ms
) {
    if (handle == nullptr || buffer == nullptr) {
        return JAL_ERR_NULL_PTR;
    }

    uint8_t rx_buf[JAL_MAX_PACKET_SIZE];
    size_t rx_len = 0;

    // Read until delimiter
    while (rx_len < sizeof(rx_buf)) {
        uint8_t byte;
        int32_t result = jal_read_raw(handle, &byte, 1, timeout_ms);
        if (result < 0) {
            return result;
        }
        if (result == 0) {
            continue; // Timeout, keep trying
        }

        if (byte == JAL_PACKET_DELIMITER) {
            if (rx_len == 0) continue; // Skip leading delimiters
            break;
        }
        rx_buf[rx_len++] = byte;
    }

    // Decode COBS
    cobs_decode_result_t decode_result = jal_cobs_decode_inplace(rx_buf, rx_len);
    if (decode_result.error != JAL_OK) {
        return static_cast<int32_t>(decode_result.error);
    }

    if (decode_result.decoded_len > buffer_size) {
        return JAL_ERR_BUFFER_OVERFLOW;
    }

    std::memcpy(buffer, rx_buf, decode_result.decoded_len);
    return static_cast<int32_t>(decode_result.decoded_len);
}

// =============================================================================
// Asynchronous I/O (background thread)
// =============================================================================

static void async_worker_thread(jal_port_handle_t* handle) {
    uint8_t read_buf[256];

    while (!handle->should_stop.load()) {
        // Check for TX data
        {
            std::unique_lock<std::mutex> lock(handle->tx_mutex);
            while (!handle->tx_queue.empty()) {
                auto packet = std::move(handle->tx_queue.front());
                handle->tx_queue.pop();
                lock.unlock();

                // Encode and send
                uint8_t encoded[JAL_MAX_PACKET_SIZE];
                int32_t encoded_len = jal_cobs_encode(
                    packet.data(), packet.size(), encoded, sizeof(encoded));
                if (encoded_len > 0) {
                    encoded[encoded_len++] = JAL_PACKET_DELIMITER;
                    jal_write_raw(handle, encoded, encoded_len, 0);
                }

                lock.lock();
            }
        }

        // Read available data
        int32_t bytes_read = jal_read_raw(handle, read_buf, sizeof(read_buf), 10);
        if (bytes_read > 0) {
            for (int32_t i = 0; i < bytes_read; i++) {
                process_rx_byte(handle, read_buf[i]);
            }
        }
    }

    handle->running.store(false);
}

JAL_EXPORT jal_error_t jal_start_async_receive(jal_port_handle_t* handle) {
    if (handle == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (!jal_is_port_open(handle)) {
        return JAL_ERR_PORT_CLOSED;
    }
    if (handle->running.load()) {
        return JAL_OK; // Already running
    }

    handle->should_stop.store(false);
    handle->running.store(true);
    handle->worker_thread = std::thread(async_worker_thread, handle);

    return JAL_OK;
}

JAL_EXPORT jal_error_t jal_stop_async_receive(jal_port_handle_t* handle) {
    if (handle == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (!handle->running.load()) {
        return JAL_OK;
    }

    handle->should_stop.store(true);
    handle->tx_cv.notify_all();

    if (handle->worker_thread.joinable()) {
        handle->worker_thread.join();
    }

    return JAL_OK;
}

JAL_EXPORT bool jal_is_async_running(jal_port_handle_t* handle) {
    if (handle == nullptr) return false;
    return handle->running.load();
}

JAL_EXPORT jal_error_t jal_send_packet_async(
    jal_port_handle_t* handle,
    const uint8_t* payload,
    size_t payload_len
) {
    if (handle == nullptr || payload == nullptr) {
        return JAL_ERR_NULL_PTR;
    }
    if (payload_len > JAL_MAX_PAYLOAD_SIZE) {
        return JAL_ERR_BUFFER_OVERFLOW;
    }
    if (!handle->running.load()) {
        return JAL_ERR_PORT_CLOSED;
    }

    {
        std::lock_guard<std::mutex> lock(handle->tx_mutex);
        handle->tx_queue.emplace(payload, payload + payload_len);
    }
    handle->tx_cv.notify_one();

    return JAL_OK;
}

// =============================================================================
// Platform-specific stubs (implemented in separate files)
// =============================================================================

#if defined(TARGET_OS_ANDROID) || defined(__ANDROID__)

JAL_EXPORT jal_port_handle_t* jal_android_create_from_fd(int fd) {
    // Implementation in android_usb.cpp
    // Uses libusb_wrap_sys_device() with fd
    (void)fd;
    return nullptr; // Stub - actual implementation in Step 3
}

#endif

#if defined(TARGET_OS_IOS) || defined(__APPLE__)
#if defined(TARGET_OS_IOS)

JAL_EXPORT jal_port_handle_t* jal_ios_create_ble(
    const char* service_uuid,
    const char* characteristic_uuid
) {
    // Implementation in ios_ble.mm
    // Uses CoreBluetooth framework
    (void)service_uuid;
    (void)characteristic_uuid;
    return nullptr; // Stub - actual implementation in Step 4
}

#endif
#endif

} // extern "C"
