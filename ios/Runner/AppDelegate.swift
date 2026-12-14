import CoreBluetooth
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var dormLockBleBridge: DormLockBleBridge?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let bridge = DormLockBleBridge()
    bridge.register(messenger: engineBridge.applicationRegistrar.messenger())
    dormLockBleBridge = bridge
  }
}

/// Native iOS CoreBluetooth bridge matching `DormLockBleBridge.kt` on Android.
///
/// Creates `CBCentralManager` lazily inside `ensurePermissions` so iOS only
/// prompts for Bluetooth permission on the user's first tap of 「开锁」.
private final class DormLockBleBridge: NSObject, FlutterStreamHandler, CBCentralManagerDelegate,
  CBPeripheralDelegate
{
  private static let methodChannelName = "app.myhzcu.my_hzcu/dorm_lock_ble"
  private static let notifyChannelName = "app.myhzcu.my_hzcu/dorm_lock_ble_notify"

  private var central: CBCentralManager?
  private var eventSink: FlutterEventSink?

  private var pendingPermissionResult: FlutterResult?
  private var pendingScanResult: FlutterResult?
  private var scanTargetNormalized = ""
  private var scanTimer: Timer?

  private var discoveredPeripherals: [String: CBPeripheral] = [:]
  private var activePeripheral: CBPeripheral?
  private var writeCharacteristic: CBCharacteristic?

  private var pendingConnectResult: FlutterResult?
  private var connectTimer: Timer?
  private var pendingDiscoverResult: FlutterResult?
  private var pendingServiceUUID: CBUUID?
  private var pendingWriteUUID: CBUUID?
  private var pendingReadUUID: CBUUID?

  func register(messenger: FlutterBinaryMessenger) {
    let methodChannel = FlutterMethodChannel(
      name: Self.methodChannelName,
      binaryMessenger: messenger
    )
    methodChannel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }

    let eventChannel = FlutterEventChannel(
      name: Self.notifyChannelName,
      binaryMessenger: messenger
    )
    eventChannel.setStreamHandler(self)
  }

  // MARK: - FlutterStreamHandler

  func onListen(withArguments arguments: Any?, eventSink events: @escaping FlutterEventSink)
    -> FlutterError?
  {
    eventSink = events
    return nil
  }

  func onCancel(withArguments arguments: Any?) -> FlutterError? {
    eventSink = nil
    return nil
  }

  // MARK: - Method Channel Dispatch

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "ensurePermissions":
      handleEnsurePermissions(result: result)
    case "scan":
      let args = call.arguments as? [String: Any]
      let targetId = args?["targetId"] as? String ?? ""
      let timeoutMs = (args?["timeoutMs"] as? NSNumber)?.doubleValue ?? 12_000
      handleScan(targetId: targetId, timeoutSeconds: max(3, min(30, timeoutMs / 1000)), result: result)
    case "connect":
      let args = call.arguments as? [String: Any]
      let address = args?["address"] as? String ?? ""
      handleConnect(address: address, result: result)
    case "discoverSubscribe":
      let args = call.arguments as? [String: Any]
      let svc = args?["serviceUuid"] as? String ?? ""
      let wr = args?["writeUuid"] as? String ?? ""
      let rd = args?["readUuid"] as? String ?? ""
      handleDiscoverSubscribe(serviceUuid: svc, writeUuid: wr, readUuid: rd, result: result)
    case "write":
      let args = call.arguments as? [String: Any]
      let hex = args?["hex"] as? String ?? ""
      handleWrite(hex: hex, result: result)
    case "disconnect":
      disconnectInternal()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func handleEnsurePermissions(result: @escaping FlutterResult) {
    if let existing = central {
      resolveBluetoothState(existing.state, result: result)
      return
    }
    pendingPermissionResult = result
    central = CBCentralManager(delegate: self, queue: nil)
  }

  private func resolveBluetoothState(_ state: CBManagerState, result: @escaping FlutterResult) {
    switch state {
    case .poweredOn:
      result(true)
    case .unauthorized:
      result(false)
    case .poweredOff:
      result(FlutterError(code: "BLUETOOTH_OFF", message: "请先打开手机蓝牙", details: nil))
    case .unsupported:
      result(FlutterError(code: "NO_BLUETOOTH", message: "此设备不支持蓝牙", details: nil))
    case .unknown, .resetting:
      pendingPermissionResult = result
    @unknown default:
      result(false)
    }
  }

  private func handleScan(
    targetId: String,
    timeoutSeconds: TimeInterval,
    result: @escaping FlutterResult
  ) {
    guard let central = central else {
      result(FlutterError(code: "NO_BLUETOOTH", message: "蓝牙尚未初始化", details: nil))
      return
    }
    guard central.state == .poweredOn else {
      resolveBluetoothState(central.state, result: result)
      return
    }

    stopScanInternal()
    scanTargetNormalized = normalizeName(targetId)
    pendingScanResult = result
    central.scanForPeripherals(
      withServices: nil,
      options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
    )

    scanTimer = Timer.scheduledTimer(withTimeInterval: timeoutSeconds, repeats: false) {
      [weak self] _ in
      guard let self, let pending = self.pendingScanResult else { return }
      self.pendingScanResult = nil
      self.stopScanInternal()
      pending(FlutterError(code: "SCAN_TIMEOUT", message: "未找到门锁，请靠近门锁后重试", details: nil))
    }
  }

  private func stopScanInternal() {
    scanTimer?.invalidate()
    scanTimer = nil
    if central?.isScanning == true {
      central?.stopScan()
    }
  }

  private func handleConnect(address: String, result: @escaping FlutterResult) {
    guard let central = central, central.state == .poweredOn else {
      result(FlutterError(code: "BLUETOOTH_OFF", message: "请先打开手机蓝牙", details: nil))
      return
    }
    guard let peripheral = discoveredPeripherals[address] else {
      result(FlutterError(code: "DEVICE_NOT_FOUND", message: "未找到目标门锁设备", details: nil))
      return
    }

    disconnectInternal()
    activePeripheral = peripheral
    peripheral.delegate = self
    pendingConnectResult = result
    connectTimer = Timer.scheduledTimer(withTimeInterval: 10, repeats: false) { [weak self] _ in
      guard let self, let pending = self.pendingConnectResult else { return }
      self.pendingConnectResult = nil
      self.disconnectInternal()
      pending(FlutterError(code: "CONNECT_TIMEOUT", message: "门锁连接超时，请重试", details: nil))
    }
    central.connect(peripheral, options: nil)
  }

  private func handleDiscoverSubscribe(
    serviceUuid: String,
    writeUuid: String,
    readUuid: String,
    result: @escaping FlutterResult
  ) {
    guard let peripheral = activePeripheral, peripheral.state == .connected else {
      result(FlutterError(code: "NOT_CONNECTED", message: "门锁未连接", details: nil))
      return
    }
    pendingServiceUUID = CBUUID(string: serviceUuid)
    pendingWriteUUID = CBUUID(string: writeUuid)
    pendingReadUUID = CBUUID(string: readUuid)
    pendingDiscoverResult = result
    peripheral.discoverServices([CBUUID(string: serviceUuid)])
  }

  private func handleWrite(hex: String, result: @escaping FlutterResult) {
    guard let peripheral = activePeripheral, let ch = writeCharacteristic else {
      result(FlutterError(code: "NOT_READY", message: "门锁蓝牙通道未就绪", details: nil))
      return
    }
    let data = hexToData(hex)
    let writeType: CBCharacteristicWriteType =
      ch.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
    peripheral.writeValue(data, for: ch, type: writeType)
    result(nil)
  }

  private func disconnectInternal() {
    stopScanInternal()
    connectTimer?.invalidate()
    connectTimer = nil
    pendingConnectResult = nil
    pendingDiscoverResult = nil
    writeCharacteristic = nil
    if let peripheral = activePeripheral {
      activePeripheral = nil
      central?.cancelPeripheralConnection(peripheral)
    }
  }

  // MARK: - CBCentralManagerDelegate

  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    if let pending = pendingPermissionResult,
      central.state != .unknown && central.state != .resetting
    {
      pendingPermissionResult = nil
      resolveBluetoothState(central.state, result: pending)
    }
  }

  func centralManager(
    _ central: CBCentralManager,
    didDiscover peripheral: CBPeripheral,
    advertisementData: [String: Any],
    rssi RSSI: NSNumber
  ) {
    guard let pending = pendingScanResult else { return }
    let rawName =
      (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
      ?? peripheral.name
      ?? ""
    guard !rawName.isEmpty else { return }
    if normalizeName(rawName) == scanTargetNormalized {
      pendingScanResult = nil
      stopScanInternal()
      let id = peripheral.identifier.uuidString
      discoveredPeripherals[id] = peripheral
      pending(["address": id, "name": rawName])
    }
  }

  func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
    connectTimer?.invalidate()
    connectTimer = nil
    if let pending = pendingConnectResult {
      pendingConnectResult = nil
      pending(nil)
    }
  }

  func centralManager(
    _ central: CBCentralManager,
    didFailToConnect peripheral: CBPeripheral,
    error: Error?
  ) {
    connectTimer?.invalidate()
    connectTimer = nil
    if let pending = pendingConnectResult {
      pendingConnectResult = nil
      pending(
        FlutterError(
          code: "CONNECT_FAILED",
          message: error?.localizedDescription ?? "门锁连接失败",
          details: nil
        )
      )
    }
  }

  // MARK: - CBPeripheralDelegate

  func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
    guard let pending = pendingDiscoverResult else { return }
    if let error {
      pendingDiscoverResult = nil
      pending(FlutterError(code: "DISCOVER_FAILED", message: error.localizedDescription, details: nil))
      return
    }
    guard let targetSvc = pendingServiceUUID,
      let service = peripheral.services?.first(where: { $0.uuid == targetSvc }),
      let writeUuid = pendingWriteUUID,
      let readUuid = pendingReadUUID
    else {
      pendingDiscoverResult = nil
      pending(FlutterError(code: "SERVICE_NOT_FOUND", message: "未找到兼容门锁服务", details: nil))
      return
    }
    peripheral.discoverCharacteristics([writeUuid, readUuid], for: service)
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didDiscoverCharacteristicsFor service: CBService,
    error: Error?
  ) {
    guard let pending = pendingDiscoverResult else { return }
    if let error {
      pendingDiscoverResult = nil
      pending(FlutterError(code: "CHAR_FAILED", message: error.localizedDescription, details: nil))
      return
    }
    guard let writeUuid = pendingWriteUUID,
      let readUuid = pendingReadUUID,
      let chars = service.characteristics,
      let wr = chars.first(where: { $0.uuid == writeUuid }),
      let rd = chars.first(where: { $0.uuid == readUuid })
    else {
      pendingDiscoverResult = nil
      pending(FlutterError(code: "CHAR_NOT_FOUND", message: "未找到门锁读写特征", details: nil))
      return
    }
    writeCharacteristic = wr
    peripheral.setNotifyValue(true, for: rd)
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didUpdateNotificationStateFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard let pending = pendingDiscoverResult else { return }
    pendingDiscoverResult = nil
    if let error {
      pending(FlutterError(code: "NOTIFY_FAILED", message: error.localizedDescription, details: nil))
    } else {
      pending(nil)
    }
  }

  func peripheral(
    _ peripheral: CBPeripheral,
    didUpdateValueFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard error == nil, let value = characteristic.value, !value.isEmpty else { return }
    let hex = value.map { String(format: "%02x", $0) }.joined()
    DispatchQueue.main.async { [weak self] in
      self?.eventSink?(hex)
    }
  }

  // MARK: - Helpers

  private func normalizeName(_ raw: String) -> String {
    raw
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .uppercased()
      .replacingOccurrences(of: "BLDLOCK", with: "BLELOCK")
      .replacingOccurrences(of: "CLELOCK", with: "BLELOCK")
  }

  private func hexToData(_ hex: String) -> Data {
    var data = Data(capacity: hex.count / 2)
    var index = hex.startIndex
    while index < hex.endIndex {
      let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) ?? hex.endIndex
      if let byte = UInt8(hex[index..<next], radix: 16) {
        data.append(byte)
      }
      index = next
    }
    return data
  }
}
