import Foundation

enum LinkError: Error {
  case denied, busy, timeout, lost, malformed, incompatible, unsupported, stopped
}

struct Request: Equatable {
  let text: String
  private init(_ text: String) { self.text = text }
  static let setup = ["ATZ", "ATE0", "ATL0", "ATS1", "ATH1", "ATSP6", "ATCAF1", "ATCRA7E8"].map(
    Request.init)
  static let pages = Array(stride(from: 0, through: 160, by: 32))
  static let sensors = [
    4, 5, 11, 12, 13, 15, 16, 31, 35, 44, 51, 66, 70, 73, 92, 94, 105, 109, 112, 122, 124, 139, 166,
  ]
  static let faults = ["03", "07", "0A"].map(Request.init)
  static let frozen = ["020200", "020C00", "020D00", "020500", "020400"].map(Request.init)
  static func pid(_ id: Int) throws -> Request {
    guard pages.contains(id) || sensors.contains(id) else { throw LinkError.denied }
    return Request(String(format: "01%02X", id))
  }
  static func approved(_ text: String) -> Bool {
    if (setup + faults + frozen).contains(where: { $0.text == text }) { return true }
    return (pages + sensors).contains { String(format: "01%02X", $0) == text }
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
@MainActor protocol Adapter: AnyObject {
  func exchange(_ request: Request) async throws -> String
}
@MainActor final class Channel {
  let adapter: Adapter
  private var busy = false
  private var next = ContinuousClock.now
  init(_ adapter: Adapter) { self.adapter = adapter }
  // One consumer drains the polling queue. Reject competing consumers.
  func send(_ request: Request) async throws -> String {
    guard !busy else { throw LinkError.busy }
    busy = true
    defer { busy = false }
    try await Task.sleep(until: next, clock: .continuous)
    try Task.checkCancellation()
    next = .now + .milliseconds(250)
    return try await adapter.exchange(request)
  }
  func initialize() async throws {
    for command in Request.setup {
      let response = try await send(command)
      if command == Request.setup.first {
        guard response.uppercased().contains("ELM327") else { throw LinkError.incompatible }
      } else {
        guard response.split(whereSeparator: { $0.isWhitespace }).last == "OK" else {
          throw LinkError.incompatible
        }
      }
    }
  }
}
