import Foundation

/// Append only. Existing preferences store an index into this list.
struct GATT: Equatable {
  let service, tx, rx: String
  // Profile references and directions are recorded in OBD_PROTOCOL.md.
  static let vgate = GATT(service: "18F0", tx: "2AF1", rx: "2AF0")
  static let vlinker = GATT(
    service: "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2",
    tx: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F",
    rx: "BEF8D6C9-9C21-4C9E-B632-BD58C1009F9F")
  static let profiles = [
    GATT(service: "FFF0", tx: "FFF2", rx: "FFF1"),
    GATT(service: "FFE0", tx: "FFE1", rx: "FFE1"),
    GATT(
      service: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E", tx: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E",
      rx: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"),
    vgate, vlinker,
  ]

  static func title(_ service: String) -> String {
    if service == vgate.service { return "IOS-Vlink · 18F0" }
    if service == vlinker.service { return "IOS-Vlink · E7810A71" }
    if service == profiles[2].service { return "Nordic UART" }
    return service
  }

  /// Match Bluetooth base UUIDs in compact and expanded form. Other vendor
  /// UUIDs must match in full, even if they start with a known short code.
  static func normalized(_ uuid: String) -> String {
    let value = uuid.uppercased()
    if value.count == 36, value.hasPrefix("0000"),
      value.hasSuffix("-0000-1000-8000-00805F9B34FB")
    {
      return String(value.dropFirst(4).prefix(4))
    }
    return value
  }

  static func candidates(_ preferences: Preferences) -> [GATT] {
    guard preferences.mode == .ble, preferences.bluetooth != nil,
      profiles.indices.contains(preferences.profile)
    else { return [] }
    return preferences.usesAutomaticGATT ? profiles : [profiles[preferences.profile]]
  }

  /// Store only profile types we recognise, not arbitrary vendor UUIDs.
  struct Discovery: Encodable, Equatable {
    let requested: String
    let detected: [String]
    let otherCount: Int

    init(candidates: [GATT], services: [String]) {
      requested = candidates.count == 1 ? candidates[0].service : "automatic"
      let ids = services.map(GATT.normalized)
      let known = GATT.profiles.map(\.service)
      detected = known.filter { ids.contains($0) }
      otherCount = ids.filter { !known.contains($0) }.count
    }
  }

  func serviceIndex(in services: [String]) -> Int? {
    let matches = services.indices.filter { Self.normalized(services[$0]) == service }
    return matches.count == 1 ? matches.first : nil
  }

  struct Attribute {
    let uuid: String
    let writable, notifiable: Bool
  }

  /// Reject ambiguous characteristics, including duplicate UUIDs within a service.
  func channels(in attributes: [Attribute]) -> (write: Int, notify: Int)? {
    let outputs = attributes.indices.filter { Self.normalized(attributes[$0].uuid) == tx }
    let inputs = attributes.indices.filter { Self.normalized(attributes[$0].uuid) == rx }
    guard outputs.count == 1, inputs.count == 1, let out = outputs.first, let input = inputs.first,
      attributes[out].writable, attributes[input].notifiable
    else { return nil }
    return (out, input)
  }
}

/// Connection breadcrumbs contain no device name, address, identifier, or reply bytes.
struct LinkDetail: Encodable, Equatable {
  enum Step: String, Encodable {
    case checkLink, bleLookup, bleConnecting, bleServices, bleChannels, bleSubscribe, bleReady
    case adapterWrite, adapterReply
  }
  var step: Step = .checkLink
  var service: String?
  var discovery: GATT.Discovery?
  private(set) var command: String?

  mutating func sending(_ packet: Transmission) {
    step = .adapterWrite
    command = String(decoding: packet.bytes.dropLast(), as: UTF8.self)
  }

  var stage: ConnectionCheck.Stage {
    guard let command else { return .checkLink }
    if command.hasPrefix("AT") { return .checkELM }
    if command == "010C" { return .checkRPM }
    if command.hasPrefix("01"), let pid = Int(command.suffix(2), radix: 16),
      Request.pages.contains(pid)
    {
      return .checkMap
    }
    if ["018B", "017A", "017C"].contains(command) { return .checkDPF }
    return .checkLink
  }

  var labelKey: String {
    if step != .adapterReply { return step.rawValue }
    return stage == .checkLink ? "adapterReply" : stage.rawValue
  }
}

/// A fresh BLE subscription may emit an old prompt before ATZ. No bytes received
/// before the first write can be used as a reply to that or any later request.
struct AdapterStream {
  private var startupBytes = 0
  private var started = false
  private var prompt = Prompt()
  private(set) var waiting = false
  private(set) var response: String?

  mutating func begin() throws {
    guard !waiting else { throw LinkError.busy }
    started = true
    prompt = Prompt()
    response = nil
    waiting = true
  }

  mutating func feed(_ data: Data, ble: Bool) throws {
    if ble && !started {
      guard data.count <= 4096 - startupBytes else { throw LinkError.malformed }
      startupBytes += data.count
      return
    }
    guard waiting, response == nil else {
      // Separately delivered CR/LF after a completed prompt is only framing.
      guard started, data.allSatisfy({ $0 == 10 || $0 == 13 || $0 == 32 || $0 == 9 })
      else { throw LinkError.malformed }
      return
    }
    response = try prompt.receive(data)
  }

  mutating func finish() { waiting = false }
}
