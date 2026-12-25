import CoreBluetooth
import Foundation
import Network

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
  private var candidates = [GATT]()
  private var probing: CBService?
  private var probingProfile: GATT?
  private var input: CBCharacteristic?
  private var stream = AdapterStream()
  private var lastStartupData = ContinuousClock.now
  private(set) var detail = LinkDetail()
  var onOpening: ((LinkDetail) -> Void)?
  private func phase(_ step: LinkDetail.Step) {
    detail.step = step
    onOpening?(detail)
  }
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
      candidates = GATT.candidates(p)
      target = id
      phase(.bleLookup)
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
    if p.mode == .ble {
      // Allow the subscription to settle before sending the first command.
      try await until(2) { ContinuousClock.now >= self.lastStartupData + .milliseconds(300) }
    }
  }
  private func beginBLE() {
    guard !failed, central.state == .poweredOn, let target, radio == nil else { return }
    if let saved = central.retrievePeripherals(withIdentifiers: [target]).first {
      pair(saved)
    } else {
      // Many adapters omit their serial service in advertisements. Only the
      // identifier chosen by the user may reach pair(_:).
      central.scanForPeripherals(withServices: nil)
    }
  }
  private func pair(_ device: CBPeripheral) {
    guard !failed, radio == nil, device.identifier == target else { return }
    phase(.bleConnecting)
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
      if (advertisementData[CBAdvertisementDataIsConnectable] as? NSNumber)?.boolValue == false {
        return
      }
      let name = advertisementData[CBAdvertisementDataLocalNameKey] as? String
      onDevice?(device.identifier, name ?? device.name ?? device.identifier.uuidString)
    } else if device.identifier == target && radio == nil {
      pair(device)
    }
  }
  func centralManager(_ central: CBCentralManager, didConnect device: CBPeripheral) {
    guard !failed, device === radio else { return }
    phase(.bleServices)
    // Enumerate service types only on the chosen peripheral. Never probe an
    // unknown service for characteristics or write to an unrecognised channel.
    device.discoverServices(nil)
  }
  func centralManager(
    _ central: CBCentralManager, didFailToConnect device: CBPeripheral, error: Error?
  ) { if device === radio { fail(.lost) } }
  func centralManager(
    _ central: CBCentralManager, didDisconnectPeripheral device: CBPeripheral, error: Error?
  ) { if device === radio { fail(.lost) } }
  func peripheral(_ device: CBPeripheral, didDiscoverServices error: Error?) {
    guard !failed, device === radio else { return }
    guard error == nil else {
      fail(.lost)
      return
    }
    detail.discovery = GATT.Discovery(
      candidates: candidates,
      services: (device.services ?? []).map { $0.uuid.uuidString })
    tryNextService(device)
  }
  private func tryNextService(_ device: CBPeripheral) {
    probing = nil
    probingProfile = nil
    let services = device.services ?? []
    let ids = services.map { $0.uuid.uuidString }
    while !candidates.isEmpty {
      let profile = candidates.removeFirst()
      guard let index = profile.serviceIndex(in: ids) else { continue }
      let service = services[index]
      probing = service
      probingProfile = profile
      detail.service = profile.service
      phase(.bleChannels)
      device.discoverCharacteristics(nil, for: service)
      return
    }
    fail(.profileMismatch)
  }
  func peripheral(
    _ device: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?
  ) {
    guard !failed, device === radio, service === probing, output == nil else { return }
    guard error == nil else {
      fail(.lost)
      return
    }
    let characteristics = service.characteristics ?? []
    let attributes = characteristics.map { c in
      GATT.Attribute(
        uuid: c.uuid.uuidString,
        writable: !c.properties.intersection([.write, .writeWithoutResponse]).isEmpty,
        notifiable: !c.properties.intersection([.notify, .indicate]).isEmpty)
    }
    guard let profile = probingProfile,
      let channels = profile.channels(in: attributes)
    else {
      tryNextService(device)
      return
    }
    output = characteristics[channels.write]
    let rx = characteristics[channels.notify]
    input = rx
    phase(.bleSubscribe)
    device.setNotifyValue(true, for: rx)
  }
  func peripheral(
    _ device: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
    error: Error?
  ) {
    guard !failed, device === radio, characteristic === input else {
      return
    }
    ready = error == nil && characteristic.isNotifying
    if !ready {
      fail(.profileMismatch)
      return
    }
    lastStartupData = .now
    phase(.bleReady)
  }
  func peripheral(
    _ device: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard !failed, device === radio, characteristic === input else { return }
    guard error == nil, let bytes = characteristic.value else {
      fail(.lost)
      return
    }
    if detail.command == nil { lastStartupData = .now }
    feed(bytes)
  }
  func peripheral(
    _ device: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?
  ) {
    guard !failed, device === radio, characteristic === output else { return }
    if error != nil {
      detail.step = .adapterWrite
      fail(.lost)
    }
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
    do { try stream.feed(data, ble: target != nil) } catch { fail(.malformed) }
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
    guard !failed else { throw failure }
    guard ready, !stream.waiting else { throw LinkError.lost }
    try Task.checkCancellation()
    let bytes = transmission.bytes
    detail.sending(transmission)
    defer { stream.finish() }
    if let socket {
      try stream.begin()
      socket.send(
        content: bytes,
        completion: .contentProcessed { [weak self] error in
          if error != nil { Task { @MainActor in self?.failed = true } }
        })
    } else if let output, let radio, radio.state == .connected {
      let type: CBCharacteristicWriteType =
        output.properties.contains(.write) ? .withResponse : .withoutResponse
      if type == .withoutResponse {
        try await until(2) { radio.canSendWriteWithoutResponse }
      }
      try stream.begin()
      radio.writeValue(bytes, for: output, type: type)
    } else {
      throw LinkError.lost
    }
    detail.step = .adapterReply
    if detail.command?.hasPrefix("AT") == true || detail.command == "0100" { onOpening?(detail) }
    try await until(detail.command == "ATZ" || detail.command == "0100" ? 10 : 5) {
      self.stream.response != nil
    }
    guard let response = stream.response else { throw LinkError.lost }
    return response
  }
  func close() {
    failed = true
    onOpening = nil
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
