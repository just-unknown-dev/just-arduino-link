package com.justarduino.link

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.hardware.usb.UsbDevice
import android.hardware.usb.UsbDeviceConnection
import android.hardware.usb.UsbManager
import android.os.Build
import android.util.Log
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result

/**
 * JustArduinoLinkPlugin handles Android USB device access for the just_arduino_link package.
 *
 * This plugin provides:
 * - USB device enumeration
 * - Permission request handling via Android's UsbManager
 * - File descriptor extraction for passing to native C++ code
 *
 * Flow:
 * 1. Dart calls "enumerateUsbDevices" to list available USB devices
 * 2. Dart calls "requestPermission" with device info
 * 3. User grants/denies permission via system dialog
 * 4. Dart calls "openDevice" to get file descriptor
 * 5. FD is passed to native C++ via FFI (jal_android_create_from_fd)
 */
class JustArduinoLinkPlugin : FlutterPlugin, MethodCallHandler {

    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var usbManager: UsbManager? = null
    
    // Track open connections so we can close them properly
    private val openConnections = mutableMapOf<Int, UsbDeviceConnection>()
    
    // Pending permission results
    private var pendingPermissionResult: Result? = null
    private var pendingPermissionDevice: UsbDevice? = null

    companion object {
        private const val TAG = "JustArduinoLink"
        private const val CHANNEL_NAME = "com.justarduino.link/usb"
        private const val ACTION_USB_PERMISSION = "com.justarduino.link.USB_PERMISSION"
        
        // Common Arduino USB VID/PIDs
        val ARDUINO_VIDS = setOf(
            0x2341,  // Arduino SA
            0x2A03,  // Arduino.org
            0x1A86,  // CH340 (common Arduino clones)
            0x10C4,  // CP210x (Silicon Labs)
            0x0403,  // FTDI
            0x067B,  // Prolific PL2303
        )
    }

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel = MethodChannel(binding.binaryMessenger, CHANNEL_NAME)
        channel.setMethodCallHandler(this)
        context = binding.applicationContext
        usbManager = context.getSystemService(Context.USB_SERVICE) as? UsbManager
        
        // Register USB permission receiver
        registerUsbReceiver()
        
        Log.i(TAG, "JustArduinoLinkPlugin attached to engine")
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        
        // Close all open connections
        openConnections.values.forEach { it.close() }
        openConnections.clear()
        
        // Unregister receiver
        try {
            context.unregisterReceiver(usbPermissionReceiver)
        } catch (e: Exception) {
            Log.w(TAG, "Failed to unregister USB receiver: ${e.message}")
        }
        
        Log.i(TAG, "JustArduinoLinkPlugin detached from engine")
    }

    override fun onMethodCall(call: MethodCall, result: Result) {
        when (call.method) {
            "enumerateUsbDevices" -> enumerateUsbDevices(result)
            "requestPermission" -> requestPermission(call, result)
            "hasPermission" -> hasPermission(call, result)
            "openDevice" -> openDevice(call, result)
            "closeDevice" -> closeDevice(call, result)
            "getArduinoDevices" -> getArduinoDevices(result)
            else -> result.notImplemented()
        }
    }

    /**
     * Enumerate all USB devices connected to the Android device.
     */
    private fun enumerateUsbDevices(result: Result) {
        val manager = usbManager
        if (manager == null) {
            result.error("USB_NOT_AVAILABLE", "USB Manager not available", null)
            return
        }

        val devices = manager.deviceList.values.map { device ->
            mapOf(
                "deviceId" to device.deviceId,
                "deviceName" to device.deviceName,
                "vendorId" to device.vendorId,
                "productId" to device.productId,
                "manufacturerName" to (device.manufacturerName ?: "Unknown"),
                "productName" to (device.productName ?: "Unknown"),
                "serialNumber" to (device.serialNumber ?: ""),
                "deviceClass" to device.deviceClass,
                "deviceSubclass" to device.deviceSubclass,
                "interfaceCount" to device.interfaceCount,
            )
        }

        Log.d(TAG, "Found ${devices.size} USB devices")
        result.success(devices)
    }

    /**
     * Get only Arduino-compatible devices (filters by known VIDs).
     */
    private fun getArduinoDevices(result: Result) {
        val manager = usbManager
        if (manager == null) {
            result.error("USB_NOT_AVAILABLE", "USB Manager not available", null)
            return
        }

        val arduinoDevices = manager.deviceList.values
            .filter { ARDUINO_VIDS.contains(it.vendorId) }
            .map { device ->
                mapOf(
                    "deviceId" to device.deviceId,
                    "deviceName" to device.deviceName,
                    "vendorId" to device.vendorId,
                    "productId" to device.productId,
                    "manufacturerName" to (device.manufacturerName ?: "Unknown"),
                    "productName" to (device.productName ?: "Unknown"),
                    "serialNumber" to (device.serialNumber ?: ""),
                )
            }

        Log.d(TAG, "Found ${arduinoDevices.size} Arduino devices")
        result.success(arduinoDevices)
    }

    /**
     * Check if we have permission to access a USB device.
     */
    private fun hasPermission(call: MethodCall, result: Result) {
        val manager = usbManager
        if (manager == null) {
            result.error("USB_NOT_AVAILABLE", "USB Manager not available", null)
            return
        }

        val deviceId = call.argument<Int>("deviceId")
        if (deviceId == null) {
            result.error("INVALID_ARGUMENT", "deviceId is required", null)
            return
        }

        val device = findDeviceById(deviceId)
        if (device == null) {
            result.error("DEVICE_NOT_FOUND", "Device not found: $deviceId", null)
            return
        }

        result.success(manager.hasPermission(device))
    }

    /**
     * Request permission to access a USB device.
     *
     * This triggers the system permission dialog. The result is returned
     * asynchronously via the broadcast receiver.
     */
    private fun requestPermission(call: MethodCall, result: Result) {
        val manager = usbManager
        if (manager == null) {
            result.error("USB_NOT_AVAILABLE", "USB Manager not available", null)
            return
        }

        val deviceId = call.argument<Int>("deviceId")
        if (deviceId == null) {
            result.error("INVALID_ARGUMENT", "deviceId is required", null)
            return
        }

        val device = findDeviceById(deviceId)
        if (device == null) {
            result.error("DEVICE_NOT_FOUND", "Device not found: $deviceId", null)
            return
        }

        // Check if already have permission
        if (manager.hasPermission(device)) {
            result.success(true)
            return
        }

        // Store pending result
        pendingPermissionResult = result
        pendingPermissionDevice = device

        // Request permission
        val permissionIntent = PendingIntent.getBroadcast(
            context,
            0,
            Intent(ACTION_USB_PERMISSION),
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
        )

        Log.d(TAG, "Requesting permission for device: ${device.deviceName}")
        manager.requestPermission(device, permissionIntent)
    }

    /**
     * Open a USB device and return the file descriptor.
     *
     * The returned FD should be passed to jal_android_create_from_fd()
     * in the native C++ code.
     */
    private fun openDevice(call: MethodCall, result: Result) {
        val manager = usbManager
        if (manager == null) {
            result.error("USB_NOT_AVAILABLE", "USB Manager not available", null)
            return
        }

        val deviceId = call.argument<Int>("deviceId")
        if (deviceId == null) {
            result.error("INVALID_ARGUMENT", "deviceId is required", null)
            return
        }

        val device = findDeviceById(deviceId)
        if (device == null) {
            result.error("DEVICE_NOT_FOUND", "Device not found: $deviceId", null)
            return
        }

        if (!manager.hasPermission(device)) {
            result.error("PERMISSION_DENIED", "No permission for device", null)
            return
        }

        // Close existing connection if any
        openConnections[deviceId]?.close()

        // Open device
        val connection = manager.openDevice(device)
        if (connection == null) {
            result.error("OPEN_FAILED", "Failed to open device", null)
            return
        }

        // Get file descriptor
        val fd = connection.fileDescriptor
        if (fd < 0) {
            connection.close()
            result.error("FD_ERROR", "Invalid file descriptor", null)
            return
        }

        // Store connection so we can close it later
        openConnections[deviceId] = connection

        Log.i(TAG, "Opened device ${device.deviceName}, FD: $fd")
        
        result.success(mapOf(
            "fileDescriptor" to fd,
            "deviceId" to deviceId,
            "deviceName" to device.deviceName,
        ))
    }

    /**
     * Close a previously opened USB device.
     */
    private fun closeDevice(call: MethodCall, result: Result) {
        val deviceId = call.argument<Int>("deviceId")
        if (deviceId == null) {
            result.error("INVALID_ARGUMENT", "deviceId is required", null)
            return
        }

        val connection = openConnections.remove(deviceId)
        if (connection != null) {
            connection.close()
            Log.i(TAG, "Closed device: $deviceId")
        }

        result.success(null)
    }

    /**
     * Find a USB device by its ID.
     */
    private fun findDeviceById(deviceId: Int): UsbDevice? {
        return usbManager?.deviceList?.values?.find { it.deviceId == deviceId }
    }

    /**
     * Register the broadcast receiver for USB permission results.
     */
    private fun registerUsbReceiver() {
        val filter = IntentFilter(ACTION_USB_PERMISSION)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(usbPermissionReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(usbPermissionReceiver, filter)
        }
    }

    /**
     * Broadcast receiver for USB permission results.
     */
    private val usbPermissionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (ACTION_USB_PERMISSION == intent.action) {
                synchronized(this) {
                    val device = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE, UsbDevice::class.java)
                    } else {
                        @Suppress("DEPRECATION")
                        intent.getParcelableExtra(UsbManager.EXTRA_DEVICE)
                    }
                    
                    val granted = intent.getBooleanExtra(UsbManager.EXTRA_PERMISSION_GRANTED, false)
                    
                    Log.d(TAG, "Permission ${if (granted) "granted" else "denied"} for: ${device?.deviceName}")
                    
                    // Complete the pending result
                    pendingPermissionResult?.success(granted)
                    pendingPermissionResult = null
                    pendingPermissionDevice = null
                }
            }
        }
    }
}
