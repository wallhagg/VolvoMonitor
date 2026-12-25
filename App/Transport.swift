import CoreBluetooth
import Foundation
import Network

struct GATT {
  let service, tx, rx: String
  static let profiles = [
    GATT(service: "FFF0", tx: "FFF2", rx: "FFF1"),
    GATT(service: "FFE0", tx: "FFE1", rx: "FFE1"),
    GATT(
      service: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E", tx: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E",
      rx: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"),
  ]
}
@MainActor
final class Transport: NSObject, Adapter, @preconcurrency CBCentralManagerDelegate,
  @preconcurrency CBPeripheralDelegate
{
  private lazy var central = CBCentralManager(delegate: self, queue: .main)
  private var radio: CBPeripheral?
  private var output: CBCharacteristic?
  private var socket: NWConnection?
  private var ready = false, failed = false, scanning = false
  private var failure = LinkError.lost
  var onDiscoveryFailure: ((LinkError) -> Void)?
  private func fail(_ issue: LinkError) {
    guard !failed else { return }
    failure = issue
    failed = true
    onDiscoveryFailure?(issue)
  }
  private var target: UUID?
  private var profile = GATT.profiles[0]
  private var prompt = Prompt()
  private var waiting = false
  private var response: String?
  var onDevice: ((UUID, String) -> Void)?
  var onService: (([NWEndpoint]) -> Void)?
  private var browser: NWBrowser?
  func browse() {
    let b = NWBrowser(for: .bonjour(type: "_obd2._tcp", domain: nil), using: .tcp)
    browser = b
    b.browseResultsChangedHandler = { [weak self] results, _ in
      Task { @MainActor in self?.onService?(results.map(\.endpoint)) }
    }
    b.stateUpdateHandler = { [weak self] state in
      if case .failed = state { Task { @MainActor in self?.fail(.lost) } }
    }
    b.start(queue: .main)
  }
  func scan() {
    scanning = true
    if central.state == .poweredOn { central.scanForPeripherals(withServices: nil) }
  }
  func open(_ p: Preferences, endpoint: NWEndpoint?) async throws {
    guard p.mode != .demo else { throw LinkError.denied }
    guard
      AdapterSettings.issue(p, serviceSelected: endpoint != nil, profiles: GATT.profiles.indices)
        == nil
    else { throw LinkError.incompatible }
    if p.mode == .ble {
      guard let id = p.bluetooth, GATT.profiles.indices.contains(p.profile) else {
        throw LinkError.incompatible
      }
      profile = GATT.profiles[p.profile]
      target = id
      beginBLE()
    } else {
      let address: NWEndpoint
      if let endpoint {
        address = endpoint
      } else {
        guard let ip = IPv4Address(p.host), let port = UInt16(exactly: p.port), port > 0,
          let tcpPort = NWEndpoint.Port(rawValue: port)
        else { throw LinkError.incompatible }
        let b = Array(ip.rawValue)
        guard
          b[0] == 10 || (b[0] == 192 && b[1] == 168) || (b[0] == 172 && (16...31).contains(b[1]))
        else { throw LinkError.incompatible }
        address = .hostPort(host: .ipv4(ip), port: tcpPort)
      }
      let params = NWParameters.tcp
      params.requiredInterfaceType = .wifi
      let conn = NWConnection(to: address, using: params)
      socket = conn
      conn.stateUpdateHandler = { [weak self] state in
        Task { @MainActor in
          guard self?.failed == false else { return }
          switch state {
          case .ready:
            self?.ready = true
            self?.listen()
          case .failed, .cancelled: self?.failed = true
          default: break
          }
        }
      }
      conn.start(queue: .main)
    }
    try await until(12) { self.ready }
  }
  private func beginBLE() {
    guard !failed, central.state == .poweredOn, let target, radio == nil else { return }
    if let saved = central.retrievePeripherals(withIdentifiers: [target]).first {
      pair(saved)
    } else {
      central.scanForPeripherals(withServices: [CBUUID(string: profile.service)])
    }
  }
  private func pair(_ device: CBPeripheral) {
    central.stopScan()
    radio = device
    device.delegate = self
    central.connect(device)
  }
  func centralManagerDidUpdateState(_ central: CBCentralManager) {
    guard !failed else { return }
    if central.state == .poweredOn {
      if scanning { scan() } else { beginBLE() }
    } else {
      switch central.state {
      case .poweredOff: fail(.bluetoothOff)
      case .unauthorized: fail(.bluetoothDenied)
      case .unsupported: fail(.bleUnavailable)
      default: break
      }
    }
  }
  func centralManager(
    _ central: CBCentralManager, didDiscover device: CBPeripheral, advertisementData: [String: Any],
    rssi RSSI: NSNumber
  ) {
    guard !failed else { return }
    if scanning {
      onDevice?(device.identifier, device.name ?? device.identifier.uuidString)
    } else if device.identifier == target && radio == nil {
      pair(device)
    }
  }
  func centralManager(_ central: CBCentralManager, didConnect device: CBPeripheral) {
    guard !failed, device === radio else { return }
    device.discoverServices([CBUUID(string: profile.service)])
  }
  func centralManager(
    _ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?
  ) { failed = true }
  func centralManager(
    _ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?
  ) { failed = true }
  func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
    guard !failed, device === radio else { return }
    guard error == nil,
      let s = device.services?.first(where: { $0.uuid == CBUUID(string: profile.service) })
    else {
      fail(.profileMismatch)
      return
    }
    device.discoverCharacteristics(nil, for: s)
  }
  func peripheral(
    _ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
  ) {
    guard !failed, device === radio else { return }
    guard error == nil,
      let tx = service.characteristics?.first(where: { $0.uuid == CBUUID(string: profile.tx) }),
      !tx.properties.intersection([.write, .writeWithoutResponse]).isEmpty,
      let rx = service.characteristics?.first(where: { $0.uuid == CBUUID(string: profile.rx) }),
      !rx.properties.intersection([.notify, .indicate]).isEmpty
    else {
      fail(.profileMismatch)
      return
    }
    output = tx
    device.setNotifyValue(true, for: rx)
  }
  func peripheral(
    _ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard !failed, device === radio, characteristic.uuid == CBUUID(string: profile.rx) else {
      return
    }
    ready = error == nil && characteristic.isNotifying
    if !ready { fail(.profileMismatch) }
  }
  func peripheral(
    _ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard !failed, device === radio else { return }
    guard error == nil, characteristic.uuid == CBUUID(string: profile.rx),
      let bytes = characteristic.value
    else {
      failed = true
      return
    }
    feed(bytes)
  }
  func peripheral(
    _ device: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    if error != nil { failed = true }
  }
  private func listen() {
    socket?.receive(minimumIncompleteLength: 1, maximumLength: 4096) {
      [weak self] data, _, done, error in
      Task { @MainActor in
        guard self?.failed == false else { return }
        if let data { self?.feed(data) }
        if done || error != nil { self?.failed = true } else { self?.listen() }
      }
    }
  }
  private func feed(_ data: Data) {
    guard waiting, response == nil else {
      failed = true
      return
    }
    do { response = try prompt.receive(data) } catch { fail(.malformed) }
  }
  private func until(_ seconds: Int, _ complete: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(seconds)
    while true {
      try Task.checkCancellation()
      guard !failed else { throw failure }
      guard ContinuousClock.now < end else { throw LinkError.timeout }
      if complete() { return }
      try await Task.sleep(for: .milliseconds(40))
    }
  }
  func exchange(_ transmission: Transmission) async throws -> String {
    guard ready, !failed, !waiting else { throw LinkError.lost }
    try Task.checkCancellation()
    let bytes = transmission.bytes
    prompt = Prompt()
    waiting = true
    response = nil
    defer { waiting = false }
    if let socket {
      socket.send(
        content: bytes,
        completion: .contentProcessed { [weak self] error in
          if error != nil { Task { @MainActor in self?.failed = true } }
        })
    } else if let output, let radio, radio.state == .connected {
      let type: CBCharacteristicWriteType =
        output.properties.contains(.write) ? .withResponse : .withoutResponse
      guard type == .withResponse || radio.canSendWriteWithoutResponse else { throw LinkError.busy }
      radio.writeValue(bytes, for: output, type: type)
    } else {
      throw LinkError.lost
    }
    try await until(5) { self.response != nil }
    guard let response else { throw LinkError.lost }
    return response
  }
  func close() {
    failed = true
    onDiscoveryFailure = nil
    onDevice = nil
    onService = nil
    ready = false
    radio?.delegate = nil
    browser?.cancel()
    socket?.cancel()
    if scanning || target != nil { central.stopScan() }
    if let radio { central.cancelPeripheralConnection(radio) }
  }
}
