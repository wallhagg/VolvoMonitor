import Foundation

enum LinkError: Error {
  case bluetoothOff, bluetoothDenied, bleUnavailable, profileMismatch
  case notAdvertised, denied, busy, timeout, lost, malformed, incompatible, unsupported
}

struct Request: Equatable {
  let text: String
  private init(_ text: String) { self.text = text }
  static let setup = ["ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATSP6", "ATCAF1", "ATCRA7E8"].map(
    Request.init)
  static let pages = Array(stride(from: 0, through: 160, by: 32))
  static let sensors = [
    4, 5, 11, 12, 13, 15, 16, 31, 35, 44, 51, 66, 70, 73, 92, 94, 105, 109, 112, 120, 122, 124, 139,
    166,
  ]
  static let calibrationSupport = Request("0900")
  static let calibrationID = Request("0904")
  static let faults = ["03", "07", "0A"].map(Request.init)
  static let frozen = ["020200", "020C00", "020D00", "020500", "020400"].map(Request.init)
  static func pid(_ id: Int) throws -> Request {
    guard pages.contains(id) || sensors.contains(id) else { throw LinkError.denied }
    return Request(String(format: "01%02X", id))
  }
  private static let fixed: [Request] =
    setup + faults + frozen + [calibrationSupport, calibrationID]
  private static let allowlist: Set<String> = Set(
    fixed.map(\.text)
      + (pages + sensors).map { String(format: "01%02X", $0) })
  static func approved(_ text: String) -> Bool {
    text.utf8.allSatisfy { $0 < 128 } && allowlist.contains(text)
  }
  func wire() throws -> Data {
    guard Self.approved(text) else { throw LinkError.denied }
    return Data((text + "\r").utf8)
  }
}
struct Prompt {
  private var bytes = Data()
  mutating func receive(_ data: Data) throws -> String? {
    guard bytes.count + data.count <= 4096 else { throw LinkError.malformed }
    bytes.append(data)
    guard bytes.contains(62) else { return nil }
    guard let text = String(data: bytes, encoding: .ascii), text.filter({ $0 == ">" }).count == 1,
      text.trimmingCharacters(in: .whitespacesAndNewlines).last == ">"
    else { throw LinkError.malformed }
    return String(text.prefix(while: { $0 != ">" })).trimmingCharacters(in: .whitespacesAndNewlines)
  }
}
// Only this file can create the immutable bytes passed to a hardware adapter.
struct Transmission {
  let bytes: Data
  fileprivate init(_ request: Request) throws { bytes = try request.wire() }
}
@MainActor protocol Adapter: AnyObject {
  func exchange(_ transmission: Transmission) async throws -> String
}
@MainActor final class Channel {
  private let adapter: Adapter
  private var busy = false
  private var started = false
  private var requestedCalibration = false
  private var permitted = Set<String>()
  private var next = ContinuousClock.now
  init(_ adapter: Adapter) { self.adapter = adapter }

  private func transfer(_ request: Request) async throws -> String {
    guard !busy else { throw LinkError.busy }
    busy = true
    defer { busy = false }
    do {
      try await Task.sleep(until: next, clock: .continuous)
      try Task.checkCancellation()
      let packet = try Transmission(request)
      next = .now + .milliseconds(250)
      let reply = try await adapter.exchange(packet)
      try Task.checkCancellation()
      return reply
    } catch {
      // A late response cannot be safely assigned to another request.
      permitted.removeAll()
      throw error
    }
  }

  func send(_ request: Request) async throws -> String {
    guard permitted.contains(request.text) else { throw LinkError.denied }
    let raw = try await transfer(request)
    if raw == "NO DATA" && request.text.hasPrefix("01") {
      permitted.remove(request.text)
    }
    return raw
  }

  enum LiveRead {
    case sample([UInt8], Values, Bool?)
    case unavailable(noData: Bool)
  }

  func readSensor(_ id: Int) async throws -> LiveRead {
    guard Request.sensors.contains(id) else { throw LinkError.denied }
    let request = try Request.pid(id)
    let raw = try await send(request)
    if raw == "NO DATA", id != 12 { return .unavailable(noData: true) }
    // Only isolate a sensor after a complete, unambiguous positive response.
    // Transport, responder, framing, mode and PID errors always end the session.
    do {
      let bytes = try OBD.payload(raw, for: request)
      do {
        let (values, flag) = try OBD.decode(id, bytes)
        return .sample(bytes, values, flag)
      } catch LinkError.malformed where id != 12 {
        permitted.remove(request.text)
        return .unavailable(noData: false)
      }
    } catch {
      permitted.removeAll()
      throw error
    }
  }

  // Only from a user action, once per initialized connection. Mode 09 has its own bitmap.
  func calibration() async throws -> [String] {
    guard !busy, !permitted.isEmpty, !requestedCalibration else { throw LinkError.denied }
    requestedCalibration = true
    let bitmap = try await transfer(.calibrationSupport)
    let available = try OBD.supported(OBD.payload(bitmap, for: .calibrationSupport), base: 0)
    guard available.contains(4) else { throw LinkError.notAdvertised }
    let raw = try await transfer(.calibrationID)
    return try OBD.calibrationIDs(OBD.payload(raw, for: .calibrationID))
  }

  @discardableResult
  func initialize(onAdapterReady: () -> Void = {}) async throws -> Set<Int> {
    guard !started else { throw LinkError.denied }
    started = true
    for command in Request.setup {
      let response = try await transfer(command)
      var lines = response.uppercased().split(whereSeparator: { $0.isNewline })
        .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
      if lines.first == command.text { lines.removeFirst() }
      guard lines.count == 1 else { throw LinkError.incompatible }
      if command == Request.setup.first {
        guard lines[0] == "ELM327" || lines[0].hasPrefix("ELM327 V") else {
          throw LinkError.incompatible
        }
      } else {
        guard lines[0] == "OK" else { throw LinkError.incompatible }
      }
    }
    onAdapterReady()
    var supported = Set<Int>()
    for base in Request.pages {
      if base != 0 && !supported.contains(base) { break }
      let request = try Request.pid(base)
      var raw = try await transfer(request)
      // Some ELM versions prepend a search status on the first OBD query.
      // Only remove this exact prefix once. Validate every CAN frame as usual.
      if base == 0, raw.hasPrefix("SEARCHING...") {
        raw = String(raw.dropFirst("SEARCHING...".count)).trimmingCharacters(
          in: .whitespacesAndNewlines)
      }
      supported.formUnion(try OBD.supported(OBD.payload(raw, for: request), base: base))
      if base == 0 && !supported.contains(12) { throw LinkError.incompatible }
    }
    let enabled = try Request.sensors.filter(supported.contains).map(Request.pid)
    permitted = Set((enabled + Request.faults + Request.frozen).map(\.text))
    return supported
  }
}
