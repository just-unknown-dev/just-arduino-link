import Foundation
import CoreBluetooth

/// Manages Bluetooth Low Energy connections for Arduino communication.
///
/// Common BLE Serial UUIDs:
/// - Nordic UART Service (NUS): 6E400001-B5A3-F393-E0A9-E50E24DCCA9E
/// - HM-10/HM-16 Service: 0000FFE0-0000-1000-8000-00805F9B34FB
class BleManager: NSObject {
    // MARK: - Common BLE Serial Service UUIDs
    
    /// Nordic UART Service UUIDs
    static let nordicUartServiceUUID = CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E")
    static let nordicUartRxCharacteristicUUID = CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")
    static let nordicUartTxCharacteristicUUID = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    
    /// HM-10/HM-16 transparent serial UUIDs
    static let hm10ServiceUUID = CBUUID(string: "0000FFE0-0000-1000-8000-00805F9B34FB")
    static let hm10CharacteristicUUID = CBUUID(string: "0000FFE1-0000-1000-8000-00805F9B34FB")
    
    // MARK: - Properties
    
    private var centralManager: CBCentralManager!
    private weak var channel: FlutterMethodChannel?
    
    private var discoveredPeripherals: [String: CBPeripheral] = [:]
    private var connectedPeripherals: [String: CBPeripheral] = [:]
    private var peripheralServices: [String: [CBService]] = [:]
    private var peripheralCharacteristics: [String: [String: CBCharacteristic]] = [:]
    
    private var connectionCompletions: [String: FlutterResult] = [:]
    private var serviceDiscoveryCompletions: [String: FlutterResult] = [:]
    private var writeCompletions: [String: FlutterResult] = [:]
    private var readCompletions: [String: FlutterResult] = [:]
    private var notifyCompletions: [String: FlutterResult] = [:]
    
    private var scanTimer: Timer?
    private var connectionTimers: [String: Timer] = [:]
    
    private(set) var isScanning = false
    
    // MARK: - Initialization
    
    init(channel: FlutterMethodChannel) {
        self.channel = channel
        super.init()
        centralManager = CBCentralManager(delegate: self, queue: DispatchQueue.main)
    }
    
    // MARK: - Scanning
    
    func startScan(serviceUUIDs: [String]?, timeoutMs: Int) {
        guard centralManager.state == .poweredOn else {
            channel?.invokeMethod("onScanError", arguments: [
                "error": "BLUETOOTH_OFF",
                "message": "Bluetooth is not powered on"
            ])
            return
        }
        
        discoveredPeripherals.removeAll()
        isScanning = true
        
        let uuids = serviceUUIDs?.map { CBUUID(string: $0) }
        centralManager.scanForPeripherals(withServices: uuids, options: [
            CBCentralManagerScanOptionAllowDuplicatesKey: false
        ])
        
        // Set timeout
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: Double(timeoutMs) / 1000.0, repeats: false) { [weak self] _ in
            self?.stopScan()
            self?.channel?.invokeMethod("onScanComplete", arguments: nil)
        }
        
        channel?.invokeMethod("onScanStarted", arguments: nil)
    }
    
    func stopScan() {
        scanTimer?.invalidate()
        scanTimer = nil
        centralManager.stopScan()
        isScanning = false
    }
    
    func getDiscoveredDevices() -> [[String: Any]] {
        return discoveredPeripherals.values.map { peripheral in
            return [
                "deviceId": peripheral.identifier.uuidString,
                "name": peripheral.name ?? "Unknown",
                "rssi": -1 // iOS doesn't store RSSI after discovery
            ]
        }
    }
    
    // MARK: - Connection
    
    func connect(deviceId: String, timeoutMs: Int, completion: @escaping FlutterResult) {
        guard let peripheral = discoveredPeripherals[deviceId] else {
            completion(FlutterError(code: "DEVICE_NOT_FOUND", message: "Device not found in discovered list", details: nil))
            return
        }
        
        connectionCompletions[deviceId] = completion
        
        // Set connection timeout
        connectionTimers[deviceId]?.invalidate()
        connectionTimers[deviceId] = Timer.scheduledTimer(withTimeInterval: Double(timeoutMs) / 1000.0, repeats: false) { [weak self] _ in
            if let completion = self?.connectionCompletions.removeValue(forKey: deviceId) {
                self?.centralManager.cancelPeripheralConnection(peripheral)
                completion(FlutterError(code: "CONNECTION_TIMEOUT", message: "Connection timed out", details: nil))
            }
        }
        
        centralManager.connect(peripheral, options: nil)
    }
    
    func disconnect(deviceId: String) {
        guard let peripheral = connectedPeripherals[deviceId] else { return }
        centralManager.cancelPeripheralConnection(peripheral)
    }
    
    func isConnected(deviceId: String) -> Bool {
        guard let peripheral = connectedPeripherals[deviceId] else { return false }
        return peripheral.state == .connected
    }
    
    func getConnectedDevices() -> [[String: Any]] {
        return connectedPeripherals.values.filter { $0.state == .connected }.map { peripheral in
            return [
                "deviceId": peripheral.identifier.uuidString,
                "name": peripheral.name ?? "Unknown"
            ]
        }
    }
    
    // MARK: - Services & Characteristics
    
    func discoverServices(deviceId: String, completion: @escaping FlutterResult) {
        guard let peripheral = connectedPeripherals[deviceId] else {
            completion(FlutterError(code: "NOT_CONNECTED", message: "Device not connected", details: nil))
            return
        }
        
        serviceDiscoveryCompletions[deviceId] = completion
        peripheral.discoverServices(nil)
    }
    
    func setNotify(deviceId: String, serviceUUID: String, characteristicUUID: String, enable: Bool, completion: @escaping FlutterResult) {
        guard let peripheral = connectedPeripherals[deviceId] else {
            completion(FlutterError(code: "NOT_CONNECTED", message: "Device not connected", details: nil))
            return
        }
        
        let key = "\(serviceUUID):\(characteristicUUID)"
        guard let characteristic = peripheralCharacteristics[deviceId]?[key] else {
            completion(FlutterError(code: "CHARACTERISTIC_NOT_FOUND", message: "Characteristic not found", details: nil))
            return
        }
        
        notifyCompletions["\(deviceId):\(key)"] = completion
        peripheral.setNotifyValue(enable, for: characteristic)
    }
    
    // MARK: - Read/Write
    
    func write(deviceId: String, serviceUUID: String, characteristicUUID: String, data: Data, withResponse: Bool, completion: @escaping FlutterResult) {
        guard let peripheral = connectedPeripherals[deviceId] else {
            completion(FlutterError(code: "NOT_CONNECTED", message: "Device not connected", details: nil))
            return
        }
        
        let key = "\(serviceUUID):\(characteristicUUID)"
        guard let characteristic = peripheralCharacteristics[deviceId]?[key] else {
            completion(FlutterError(code: "CHARACTERISTIC_NOT_FOUND", message: "Characteristic not found", details: nil))
            return
        }
        
        let type: CBCharacteristicWriteType = withResponse ? .withResponse : .withoutResponse
        
        if withResponse {
            writeCompletions["\(deviceId):\(key)"] = completion
        }
        
        peripheral.writeValue(data, for: characteristic, type: type)
        
        if !withResponse {
            completion(nil)
        }
    }
    
    func read(deviceId: String, serviceUUID: String, characteristicUUID: String, completion: @escaping FlutterResult) {
        guard let peripheral = connectedPeripherals[deviceId] else {
            completion(FlutterError(code: "NOT_CONNECTED", message: "Device not connected", details: nil))
            return
        }
        
        let key = "\(serviceUUID):\(characteristicUUID)"
        guard let characteristic = peripheralCharacteristics[deviceId]?[key] else {
            completion(FlutterError(code: "CHARACTERISTIC_NOT_FOUND", message: "Characteristic not found", details: nil))
            return
        }
        
        readCompletions["\(deviceId):\(key)"] = completion
        peripheral.readValue(for: characteristic)
    }
    
    // MARK: - MTU & State
    
    func getMtu(deviceId: String) -> Int {
        guard let peripheral = connectedPeripherals[deviceId] else { return 20 }
        // iOS automatically negotiates maximum MTU (up to 512 bytes)
        // The usable payload is MTU - 3 (for ATT header)
        if #available(iOS 9.0, *) {
            return peripheral.maximumWriteValueLength(for: .withoutResponse) + 3
        }
        return 20 // Default BLE MTU
    }
    
    func getBluetoothState() -> String {
        switch centralManager.state {
        case .unknown: return "unknown"
        case .resetting: return "resetting"
        case .unsupported: return "unsupported"
        case .unauthorized: return "unauthorized"
        case .poweredOff: return "off"
        case .poweredOn: return "on"
        @unknown default: return "unknown"
        }
    }
}

// MARK: - CBCentralManagerDelegate

extension BleManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let state = getBluetoothState()
        channel?.invokeMethod("onBluetoothStateChanged", arguments: ["state": state])
        
        if central.state != .poweredOn && isScanning {
            stopScan()
        }
    }
    
    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String : Any], rssi RSSI: NSNumber) {
        let deviceId = peripheral.identifier.uuidString
        discoveredPeripherals[deviceId] = peripheral
        
        var manufacturerData: [UInt8]? = nil
        if let data = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
            manufacturerData = [UInt8](data)
        }
        
        var serviceUUIDs: [String] = []
        if let uuids = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] {
            serviceUUIDs = uuids.map { $0.uuidString }
        }
        
        channel?.invokeMethod("onDeviceDiscovered", arguments: [
            "deviceId": deviceId,
            "name": peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? "Unknown",
            "rssi": RSSI.intValue,
            "manufacturerData": manufacturerData as Any,
            "serviceUUIDs": serviceUUIDs,
            "isConnectable": advertisementData[CBAdvertisementDataIsConnectable] as? Bool ?? true
        ])
    }
    
    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        let deviceId = peripheral.identifier.uuidString
        
        connectionTimers[deviceId]?.invalidate()
        connectionTimers.removeValue(forKey: deviceId)
        
        connectedPeripherals[deviceId] = peripheral
        peripheral.delegate = self
        
        if let completion = connectionCompletions.removeValue(forKey: deviceId) {
            completion([
                "deviceId": deviceId,
                "name": peripheral.name ?? "Unknown"
            ])
        }
        
        channel?.invokeMethod("onDeviceConnected", arguments: [
            "deviceId": deviceId,
            "name": peripheral.name ?? "Unknown"
        ])
    }
    
    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        
        connectionTimers[deviceId]?.invalidate()
        connectionTimers.removeValue(forKey: deviceId)
        
        if let completion = connectionCompletions.removeValue(forKey: deviceId) {
            completion(FlutterError(
                code: "CONNECTION_FAILED",
                message: error?.localizedDescription ?? "Connection failed",
                details: nil
            ))
        }
        
        channel?.invokeMethod("onConnectionError", arguments: [
            "deviceId": deviceId,
            "error": error?.localizedDescription ?? "Connection failed"
        ])
    }
    
    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        
        connectedPeripherals.removeValue(forKey: deviceId)
        peripheralServices.removeValue(forKey: deviceId)
        peripheralCharacteristics.removeValue(forKey: deviceId)
        
        channel?.invokeMethod("onDeviceDisconnected", arguments: [
            "deviceId": deviceId,
            "error": error?.localizedDescription
        ])
    }
}

// MARK: - CBPeripheralDelegate

extension BleManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        
        if let error = error {
            if let completion = serviceDiscoveryCompletions.removeValue(forKey: deviceId) {
                completion(FlutterError(code: "SERVICE_DISCOVERY_FAILED", message: error.localizedDescription, details: nil))
            }
            return
        }
        
        guard let services = peripheral.services else {
            if let completion = serviceDiscoveryCompletions.removeValue(forKey: deviceId) {
                completion([])
            }
            return
        }
        
        peripheralServices[deviceId] = services
        peripheralCharacteristics[deviceId] = [:]
        
        // Discover characteristics for all services
        for service in services {
            peripheral.discoverCharacteristics(nil, for: service)
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        
        if let error = error {
            if let completion = serviceDiscoveryCompletions.removeValue(forKey: deviceId) {
                completion(FlutterError(code: "CHARACTERISTIC_DISCOVERY_FAILED", message: error.localizedDescription, details: nil))
            }
            return
        }
        
        // Store characteristics keyed by service:characteristic UUID
        for characteristic in service.characteristics ?? [] {
            let key = "\(service.uuid.uuidString):\(characteristic.uuid.uuidString)"
            peripheralCharacteristics[deviceId]?[key] = characteristic
        }
        
        // Check if all services have been processed
        let allCharacteristicsDiscovered = peripheral.services?.allSatisfy { svc in
            return svc.characteristics != nil
        } ?? true
        
        if allCharacteristicsDiscovered {
            if let completion = serviceDiscoveryCompletions.removeValue(forKey: deviceId) {
                let result = peripheral.services?.map { service -> [String: Any] in
                    return [
                        "uuid": service.uuid.uuidString,
                        "isPrimary": service.isPrimary,
                        "characteristics": service.characteristics?.map { char -> [String: Any] in
                            return [
                                "uuid": char.uuid.uuidString,
                                "properties": characteristicPropertiesToList(char.properties)
                            ]
                        } ?? []
                    ]
                } ?? []
                completion(result)
            }
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        let key = "\(characteristic.service?.uuid.uuidString ?? ""):\(characteristic.uuid.uuidString)"
        
        if let error = error {
            if let completion = readCompletions.removeValue(forKey: "\(deviceId):\(key)") {
                completion(FlutterError(code: "READ_FAILED", message: error.localizedDescription, details: nil))
            }
            return
        }
        
        let data = characteristic.value ?? Data()
        
        // Check if this was a read request
        if let completion = readCompletions.removeValue(forKey: "\(deviceId):\(key)") {
            completion(FlutterStandardTypedData(bytes: data))
            return
        }
        
        // This is a notification
        channel?.invokeMethod("onCharacteristicChanged", arguments: [
            "deviceId": deviceId,
            "serviceUUID": characteristic.service?.uuid.uuidString ?? "",
            "characteristicUUID": characteristic.uuid.uuidString,
            "data": FlutterStandardTypedData(bytes: data)
        ])
    }
    
    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        let key = "\(characteristic.service?.uuid.uuidString ?? ""):\(characteristic.uuid.uuidString)"
        
        if let completion = writeCompletions.removeValue(forKey: "\(deviceId):\(key)") {
            if let error = error {
                completion(FlutterError(code: "WRITE_FAILED", message: error.localizedDescription, details: nil))
            } else {
                completion(nil)
            }
        }
    }
    
    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        let deviceId = peripheral.identifier.uuidString
        let key = "\(characteristic.service?.uuid.uuidString ?? ""):\(characteristic.uuid.uuidString)"
        
        if let completion = notifyCompletions.removeValue(forKey: "\(deviceId):\(key)") {
            if let error = error {
                completion(FlutterError(code: "NOTIFY_FAILED", message: error.localizedDescription, details: nil))
            } else {
                completion(characteristic.isNotifying)
            }
        }
    }
    
    // MARK: - Helpers
    
    private func characteristicPropertiesToList(_ properties: CBCharacteristicProperties) -> [String] {
        var result: [String] = []
        if properties.contains(.broadcast) { result.append("broadcast") }
        if properties.contains(.read) { result.append("read") }
        if properties.contains(.writeWithoutResponse) { result.append("writeWithoutResponse") }
        if properties.contains(.write) { result.append("write") }
        if properties.contains(.notify) { result.append("notify") }
        if properties.contains(.indicate) { result.append("indicate") }
        if properties.contains(.authenticatedSignedWrites) { result.append("authenticatedSignedWrites") }
        if properties.contains(.extendedProperties) { result.append("extendedProperties") }
        return result
    }
}
