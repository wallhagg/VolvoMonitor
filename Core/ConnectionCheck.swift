import Foundation

enum AdapterSettings {
  enum Issue: String { case chooseBLE, invalidProfile, invalidAddress, invalidPort }

  static func issue(_ p: Preferences, serviceSelected: Bool, profiles: Range<Int>) -> Issue? {
    switch p.mode {
    case .demo: return nil
    case .ble:
      guard p.bluetooth != nil else { return .chooseBLE }
      return profiles.contains(p.profile) ? nil : .invalidProfile
    case .wifi:
      if serviceSelected { return nil }
      guard privateIPv4(p.host) else { return .invalidAddress }
      return (1...65535).contains(p.port) ? nil : .invalidPort
    }
  }

  static func privateIPv4(_ text: String) -> Bool {
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count == 4 else { return false }
    let bytes = parts.compactMap { part -> UInt8? in
      guard let byte = UInt8(part), String(byte) == part else { return nil }
      return byte
    }
    guard bytes.count == 4 else { return false }
    return bytes[0] == 10 || (bytes[0] == 192 && bytes[1] == 168)
      || (bytes[0] == 172 && (16...31).contains(bytes[1]))
  }
}

/// One user-initiated test. Neither trips nor live telemetry consume these observations.
struct ConnectionCheck: Encodable {
  enum Stage: String, Encodable, CaseIterable {
    case checkLink, checkELM, checkMap, checkRPM, checkDPF
  }
  enum Result: String, Encodable {
    case checkPassed, checkLimited, checkEngineOff, checkCancelled, checkFailed
  }
  enum Signal: String, CaseIterable {
    case rpm, status, differential, inlet, outlet
    var pid: Int {
      switch self {
      case .rpm: return 12
      case .status: return 139
      case .differential: return 122
      case .inlet, .outlet: return 124
      }
    }
  }
  let mode: Mode
  private(set) var stage: Stage = .checkLink
  private(set) var result: Result?
  private(set) var reason: String?
  private(set) var link: LinkDetail?
  private(set) var supportedCount: Int?
  private(set) var outcomes: [String: VehicleReport.Outcome] = [:]
  private(set) var values = Values()
  private(set) var regenerating: Bool?
  // Export only capability information. No identifiers, readings, payloads or timestamps.
  enum CodingKeys: String, CodingKey {
    case mode, stage, result, reason, supportedCount, outcomes, link
  }
  init(mode: Mode) { self.mode = mode }

  func export() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }

  var hint: String {
    if reason == "invalidProfile", let detail = link {
      if detail.step == .bleServices, let discovery = detail.discovery {
        if discovery.requested != "automatic", !discovery.detected.isEmpty,
          !discovery.detected.contains(discovery.requested)
        {
          return "tryAutoGATT"
        }
        return discovery.detected.isEmpty ? "noKnownGATT" : "ambiguousGATT"
      }
      if detail.step == .bleChannels { return "missingGATTChannels" }
      if detail.step == .bleSubscribe { return "gattSubscriptionFailed" }
    }
    if link?.step == .adapterWrite && mode == .ble { return "checkBLEHelp" }
    if let command = link?.command, !command.hasPrefix("AT") { return "checkVehicleHelp" }
    switch stage {
    case .checkLink: return mode == .ble ? "checkBLEHelp" : "checkWiFiHelp"
    case .checkELM: return "checkAdapterHelp"
    default: return "checkVehicleHelp"
    }
  }

  mutating func fail(_ error: Error, link detail: LinkDetail? = nil) {
    guard result == nil else { return }
    if error is CancellationError {
      result = .checkCancelled
      return
    }
    result = .checkFailed
    link = detail
    if stage == .checkLink, let detail { stage = detail.stage }
    switch error as? LinkError {
    case .bluetoothOff: reason = "bluetoothOff"
    case .bluetoothDenied: reason = "bluetoothDenied"
    case .bleUnavailable: reason = "bleUnavailable"
    case .profileMismatch: reason = "invalidProfile"
    case .busy: reason = "adapterBusy"
    case .timeout: reason = "checkTimeout"
    case .unsupported: reason = "noDataPID"
    case .malformed: reason = "invalidPID"
    case .incompatible: reason = stage == .checkMap ? "checkMissingRPM" : "checkELMError"
    default: reason = "checkLost"
    }
  }

  @MainActor static func run(
    _ channel: Channel, mode: Mode, openedLink: LinkDetail? = nil,
    progress: (ConnectionCheck) -> Void
  ) async throws -> ConnectionCheck {
    var check = ConnectionCheck(mode: mode)
    if mode == .ble, openedLink?.step == .bleReady { check.link = openedLink }
    try Task.checkCancellation()
    check.stage = .checkELM
    progress(check)
    let supported = try await channel.initialize {
      check.stage = .checkMap
      progress(check)
    }
    check.supportedCount = Request.sensors.filter(supported.contains).count
    for signal in Signal.allCases where !supported.contains(signal.pid) {
      check.outcomes[signal.rawValue] = .notAdvertised
    }
    for pid in [12, 139, 122, 124] {
      try Task.checkCancellation()
      check.stage = pid == 12 ? .checkRPM : .checkDPF
      progress(check)
      guard supported.contains(pid) else { continue }
      let request = try Request.pid(pid)
      let raw = try await channel.send(request)
      let signals = Signal.allCases.filter { $0.pid == pid }
      if raw == "NO DATA" {
        for signal in signals { check.outcomes[signal.rawValue] = .noDataPID }
        progress(check)
        if pid == 12 { throw LinkError.unsupported }
        continue
      }
      do {
        let (fields, flag) = try OBD.decode(pid, OBD.payload(raw, for: request))
        for signal in signals {
          let present: Bool
          if signal == .status {
            check.regenerating = flag
            present = flag != nil
          } else if let metric = Metric(rawValue: signal.rawValue), let value = fields[metric] {
            check.values[metric] = value
            present = true
          } else {
            present = false
          }
          check.outcomes[signal.rawValue] = present ? .observedPID : .missingField
        }
      } catch {
        for signal in signals { check.outcomes[signal.rawValue] = .invalidPID }
        progress(check)
        throw error
      }
      if pid == 12 && check.values[.rpm] == 0 {
        check.result = .checkEngineOff
        return check
      }
    }
    check.result =
      Signal.allCases.allSatisfy { check.outcomes[$0.rawValue] == .observedPID }
      ? .checkPassed : .checkLimited
    return check
  }
}

/// Test fixture for the explicit demo mode only. No transport is constructed.
@MainActor final class DemoCheckAdapter: Adapter {
  func exchange(_ transmission: Transmission) async throws -> String {
    let command = String(decoding: transmission.bytes.dropLast(), as: UTF8.self)
    if command == "ATZ" { return "ELM327 v2.1" }
    if Request.setup.contains(where: { $0.text == command }) { return "OK" }
    switch command {
    case "0100": return "7E8 06 41 00 00 10 00 01"
    case "0120": return "7E8 06 41 20 00 00 00 01"
    case "0140": return "7E8 06 41 40 00 00 00 01"
    case "0160": return "7E8 06 41 60 00 00 00 51"
    case "0180": return "7E8 06 41 80 00 20 00 00"
    case "010C": return "7E8 04 41 0C 0C 80"
    case "018B": return "7E8 10 09 41 8B 01 00 00 00\r7E8 21 00 00 00"
    case "017A": return "7E8 10 09 41 7A 01 00 32 00\r7E8 21 00 00 00"
    case "017C": return "7E8 10 0B 41 7C 01 09 60 00\r7E8 21 00 00 00 00 00"
    default: throw LinkError.denied
    }
  }
}
