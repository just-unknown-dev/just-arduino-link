import Flutter
import UIKit
import CoreBluetooth

/// Flutter plugin for Just Arduino Link iOS implementation.
///
/// Provides CoreBluetooth BLE connectivity for communicating with
/// Arduino boards using BLE serial (e.g., HM-10, Bluetooth Bee, or
/// boards with native BLE like Arduino Nano 33 BLE).
public class JustArduinoLinkPlugin: NSObject, FlutterPlugin {
    private var bleManager: BleManager?
    private var channel: FlutterMethodChannel?
    
    public static func register(with registrar: FlutterPluginRegistrar) {
        let channel = FlutterMethodChannel(
            name: "com.justarduino.link/ble",
            binaryMessenger: registrar.messenger()
        )
        let instance = JustArduinoLinkPlugin()
        instance.channel = channel
        instance.bleManager = BleManager(channel: channel)
        registrar.addMethodCallDelegate(instance, channel: channel)
    }
    
    public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
        guard let bleManager = bleManager else {
            result(FlutterError(code: "NOT_INITIALIZED", message: "BLE manager not initialized", details: nil))
            return
        }
        
        switch call.method {
        case "startScan":
            let args = call.arguments as? [String: Any]
            let serviceUUIDs = args?["serviceUUIDs"] as? [String]
            let timeout = args?["timeoutMs"] as? Int ?? 10000
            bleManager.startScan(serviceUUIDs: serviceUUIDs, timeoutMs: timeout)
            result(nil)
            
        case "stopScan":
            bleManager.stopScan()
            result(nil)
            
        case "isScanning":
            result(bleManager.isScanning)
            
        case "getDiscoveredDevices":
            result(bleManager.getDiscoveredDevices())
            
        case "connect":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId required", details: nil))
                return
            }
            let timeout = args["timeoutMs"] as? Int ?? 30000
            bleManager.connect(deviceId: deviceId, timeoutMs: timeout, completion: result)
            
        case "disconnect":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId required", details: nil))
                return
            }
            bleManager.disconnect(deviceId: deviceId)
            result(nil)
            
        case "isConnected":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId required", details: nil))
                return
            }
            result(bleManager.isConnected(deviceId: deviceId))
            
        case "getConnectedDevices":
            result(bleManager.getConnectedDevices())
            
        case "discoverServices":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId required", details: nil))
                return
            }
            bleManager.discoverServices(deviceId: deviceId, completion: result)
            
        case "setNotifyCharacteristic":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String,
                  let serviceUUID = args["serviceUUID"] as? String,
                  let characteristicUUID = args["characteristicUUID"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId, serviceUUID, characteristicUUID required", details: nil))
                return
            }
            let enable = args["enable"] as? Bool ?? true
            bleManager.setNotify(
                deviceId: deviceId,
                serviceUUID: serviceUUID,
                characteristicUUID: characteristicUUID,
                enable: enable,
                completion: result
            )
            
        case "writeCharacteristic":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String,
                  let serviceUUID = args["serviceUUID"] as? String,
                  let characteristicUUID = args["characteristicUUID"] as? String,
                  let data = args["data"] as? FlutterStandardTypedData else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId, serviceUUID, characteristicUUID, data required", details: nil))
                return
            }
            let withResponse = args["withResponse"] as? Bool ?? true
            bleManager.write(
                deviceId: deviceId,
                serviceUUID: serviceUUID,
                characteristicUUID: characteristicUUID,
                data: data.data,
                withResponse: withResponse,
                completion: result
            )
            
        case "readCharacteristic":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String,
                  let serviceUUID = args["serviceUUID"] as? String,
                  let characteristicUUID = args["characteristicUUID"] as? String else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId, serviceUUID, characteristicUUID required", details: nil))
                return
            }
            bleManager.read(
                deviceId: deviceId,
                serviceUUID: serviceUUID,
                characteristicUUID: characteristicUUID,
                completion: result
            )
            
        case "requestMtu":
            guard let args = call.arguments as? [String: Any],
                  let deviceId = args["deviceId"] as? String,
                  let mtu = args["mtu"] as? Int else {
                result(FlutterError(code: "INVALID_ARGS", message: "deviceId, mtu required", details: nil))
                return
            }
            // iOS automatically negotiates MTU, but we can return the current value
            result(bleManager.getMtu(deviceId: deviceId))
            
        case "getBluetoothState":
            result(bleManager.getBluetoothState())
            
        default:
            result(FlutterMethodNotImplemented)
        }
    }
}
