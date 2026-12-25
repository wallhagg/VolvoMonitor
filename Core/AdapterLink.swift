import Foundation

/// Only explicitly supported serial profiles, in the order used by saved 1.7 preferences.
struct GATT: Equatable {
  let service, tx, rx: String
  static let profiles = [
    GATT(service: "FFF0", tx: "FFF2", rx: "FFF1"),
    GATT(service: "FFE0", tx: "FFE1", rx: "FFE1"),
    GATT(
      service: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E", tx: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E",
      rx: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"),
  ]
  static func candidates(_ preferences: Preferences) -> [GATT] {
    guard preferences.mode == .ble, preferences.bluetooth != nil,
      profiles.indices.contains(preferences.profile)
    else { return [] }
    return preferences.usesAutomaticGATT ? profiles : [profiles[preferences.profile]]
  }

  struct Attribute {
    let uuid: String
    let writable, notifiable: Bool
  }

  /// Reject ambiguous characteristics, including duplicate UUIDs within a service.
  func channels(in attributes: [Attribute]) -> (write: Int, notify: Int)? {
    let outputs = attributes.indices.filter { attributes[$0].uuid == tx }
    let inputs = attributes.indices.filter { attributes[$0].uuid == rx }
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
