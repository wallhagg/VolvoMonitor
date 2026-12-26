import Foundation

/// Keep the date in local history, outside the small shareable error report.
struct MonitoringIssue: Codable {
  enum Effect: String, Codable { case sensorSkipped, monitoringInterrupted }
  struct Details: Codable {
    let mode: Mode
    let effect: Effect
    let step: String
    let command: String?
    let service: String?
    let reason: String
  }
  let time: Date
  let details: Details

  init(mode: Mode, effect: Effect, link: LinkDetail?, reason: String, at time: Date) {
    self.time = time
    details = Details(
      mode: mode, effect: effect, step: link?.step.rawValue ?? "checkLink",
      command: link?.command, service: link?.service, reason: reason)
  }

  func export() throws -> Data {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(details)
  }
}

/// A snapshot of standard reads already performed. No command text is accepted as input.
struct VehicleReport: Codable {
  enum Outcome: String, Codable {
    case notAdvertised, waitingForPID, observedPID, missingField, noDataPID, invalidPID
  }
  struct Observation: Codable {
    let time: Date
    let outcome: Outcome
    let payload: String?
    let fields: [String: Double]
    let regeneration: Bool?
    let activeType: Bool?
  }
  let profile: String
  let expectedEngine: String
  let expectedECU: String
  let manufacturerVerified: Bool
  let responseID: String
  let started: Date
  let transport: Mode
  let advertised: [Int]
  var lastIssue: MonitoringIssue?
  var calibrationIDs: [String] = []
  enum CalibrationState: String, Codable {
    case notRequested, notAdvertised, noDataPID, invalidPID, read
  }
  var calibrationState = CalibrationState.notRequested
  private(set) var readings: [String: Observation] = [:]
  init(started: Date, transport: Mode, supported: Set<Int>) {
    profile = "Volvo V40 II D4 130 kW"
    expectedEngine = "D5204T4"
    expectedECU = "Bosch EDC17CP48"
    manufacturerVerified = false
    responseID = "7E8"
    self.started = started
    self.transport = transport
    advertised = supported.sorted()
  }

  static func key(_ id: Int) -> String { String(format: "01%02X", id) }
  func observation(_ id: Int) -> Observation? { readings[Self.key(id)] }
  func outcome(_ id: Int, metric: Metric? = nil, flag: Bool = false) -> Outcome {
    guard advertised.contains(id) else { return .notAdvertised }
    guard let entry = observation(id) else { return .waitingForPID }
    guard entry.outcome == .observedPID else { return entry.outcome }
    if flag && entry.regeneration == nil { return .missingField }
    if let metric, entry.fields[metric.rawValue] == nil { return .missingField }
    return .observedPID
  }

  mutating func record(_ id: Int, bytes: [UInt8], fields: Values, flag: Bool?, at time: Date) {
    guard advertised.contains(id), Request.sensors.contains(id) else { return }
    // A type bit has no bearing on the current cycle without a supported, set status bit.
    let type =
      id == 139 && bytes.count == 7 && flag == true && bytes[0] & 2 != 0 ? bytes[1] & 2 != 0 : nil
    readings[Self.key(id)] = Observation(
      time: time, outcome: .observedPID,
      payload: bytes.map { String(format: "%02X", $0) }.joined(separator: " "),
      fields: Dictionary(uniqueKeysWithValues: fields.map { ($0.key.rawValue, $0.value) }),
      regeneration: flag, activeType: type)
  }

  mutating func failed(_ id: Int, noData: Bool, at time: Date) {
    guard advertised.contains(id), Request.sensors.contains(id) else { return }
    readings[Self.key(id)] = Observation(
      time: time, outcome: noData ? .noDataPID : .invalidPID,
      payload: nil, fields: [:], regeneration: nil, activeType: nil)
  }

  func export() throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(self)
  }
}
