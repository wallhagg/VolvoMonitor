import Foundation

/// One pass over the existing read-only commands. No replies from previous scans are reused.
struct DTCScan: Codable, Identifiable {
  enum Response: String, Codable { case read, noDataPID, invalidPID }
  let id: UUID
  let started: Date
  let demo: Bool
  private(set) var updated: Date
  private(set) var responses: [String: Response] = [:]
  private(set) var faults: [Fault] = []
  private(set) var freezeCode: String?
  private(set) var freeze = Values()

  init(at time: Date, demo: Bool) {
    id = UUID()
    started = time
    updated = time
    self.demo = demo
  }

  var next: Request? {
    if let request = Request.faults.first(where: { responses[$0.text] == nil }) { return request }
    guard let first = Request.frozen.first else { return nil }
    if responses[first.text] == nil { return first }
    guard freezeCode != nil else { return nil }
    return Request.frozen.dropFirst().first { responses[$0.text] == nil }
  }
  var completeDTC: Bool {
    Request.faults.allSatisfy { responses[$0.text] == .read }
  }
  var status: String {
    if next != nil { return "scanInterrupted" }
    if completeDTC { return "read" }
    return Request.faults.contains { responses[$0.text] == .read } ? "partial" : "unavailable"
  }
  var freezeStatus: String {
    guard let key = Request.frozen.first?.text, let response = responses[key] else {
      return "scanSkipped"
    }
    guard response == .read else { return response.rawValue }
    guard freezeCode != nil else { return "noFreeze" }
    return Request.frozen.allSatisfy { responses[$0.text] == .read } ? "read" : "partial"
  }
  var canReportEmpty: Bool { completeDTC && faults.isEmpty }

  mutating func receive(_ raw: String, for request: Request, at time: Date) throws {
    guard request == next else { throw LinkError.denied }
    updated = time
    if raw == "NO DATA" {
      responses[request.text] = .noDataPID
      return
    }
    do {
      let bytes = try OBD.payload(raw, for: request)
      if Request.faults.contains(request) {
        let codes = try OBD.codes(bytes)
        guard Set(codes).count == codes.count, codes.count == Int(bytes.first ?? 0)
        else { throw LinkError.malformed }
        faults += codes.map { Fault(category: request.text, code: $0, time: time) }
      } else if request == Request.frozen.first {
        freezeCode = try OBD.codes(bytes, freeze: true).first
      } else if let pid = Int(request.text.dropFirst(2).prefix(2), radix: 16) {
        let fields = try OBD.decode(pid, bytes).0
        freeze.merge(fields) { _, latest in latest }
      }
      responses[request.text] = .read
    } catch { responses[request.text] = .invalidPID }
  }

  struct Changes: Equatable {
    let appeared, repeated, absent: [String]
  }
  func changes(from previous: DTCScan, category: String) -> Changes? {
    guard Request.faults.contains(where: { $0.text == category }),
      demo == previous.demo, previous.id != id, previous.started <= started,
      responses[category] == .read, previous.responses[category] == .read
    else { return nil }
    let old = Set(previous.faults.filter { $0.category == category }.map(\.code))
    let now = Set(faults.filter { $0.category == category }.map(\.code))
    return Changes(
      appeared: now.subtracting(old).sorted(), repeated: now.intersection(old).sorted(),
      absent: old.subtracting(now).sorted())
  }

  func matches(_ text: String) -> Bool {
    let key = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    return key.isEmpty || faults.contains { $0.code.contains(key) }
      || freezeCode?.contains(key) == true
  }

  func export() throws -> Data {
    struct Report: Encodable {
      let demo: Bool
      let started, updated: Date
      let completeDTC: Bool
      let status, freezeStatus: String
      let responses: [String: Response]
      let faults: [Fault]
      let freezeCode: String?
      let freezeValues: [String: Double]
      let units: [String: String]
    }
    let report = Report(
      demo: demo, started: started, updated: updated, completeDTC: completeDTC,
      status: status, freezeStatus: freezeStatus, responses: responses, faults: faults,
      freezeCode: freezeCode,
      freezeValues: Dictionary(uniqueKeysWithValues: freeze.map { ($0.key.rawValue, $0.value) }),
      units: Dictionary(uniqueKeysWithValues: freeze.keys.map { ($0.rawValue, $0.unit) }))
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(report)
  }
}

extension Trip {
  mutating func keep(_ scan: DTCScan) {
    guard demo == scan.demo, !scan.responses.isEmpty else { return }
    if scans == nil { scans = [] }
    if scans?.last?.id == scan.id { scans?.removeLast() }
    scans?.append(scan)
    for fault in scan.faults where !faults.contains(where: { $0.id == fault.id }) {
      faults.append(fault)
    }
    freeze = scan.freeze
    freezeCode = scan.freezeCode
  }
}
