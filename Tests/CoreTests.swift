import XCTest

@testable import MonitorCore

final class CoreTests: XCTestCase {
  func testFreshness() {
    let r = Reading(value: 12, time: Date())
    XCTAssertEqual(r.current(r.time), 12)
    XCTAssertNil(r.current(r.time.addingTimeInterval(16)))
    XCTAssertEqual(Metric.coolant.display(0, imperial: true), "32.0 °F")
  }
}
extension CoreTests {
  func testDemoCycle() {
    XCTAssertTrue(Demo(tick: 30).active)
    XCTAssertLessThan(Demo(tick: 60).values[.grams]!, Demo(tick: 30).values[.grams]!)
    XCTAssertFalse(Demo(tick: 61).active)
    XCTAssertTrue(Demo(tick: 100).interrupted)
    XCTAssertTrue(Demo(tick: 105).values.isEmpty)
    XCTAssertEqual(Demo(tick: 135).values[.rpm], 0)
  }
}
extension CoreTests {
  func testAllowlist() throws {
    for bad in ["04", "010C\r04", "22F190", "ATSH7E0", "2E", "31", "10", "27", "03 ", "0100\n"] {
      XCTAssertFalse(Request.approved(bad))
    }
    XCTAssertThrowsError(try Request.pid(0x100))
    XCTAssertEqual(try Request.pid(12).wire(), Data("010C\r".utf8))
  }
  func testPrompt() throws {
    var p = Prompt()
    XCTAssertNil(try p.receive(Data("7E8 ".utf8)))
    XCTAssertEqual(try p.receive(Data("04 41 0C 10 00\r>".utf8)), "7E8 04 41 0C 10 00")
    XCTAssertThrowsError(try p.receive(Data(">".utf8)))
  }
}
extension CoreTests {
  func testFrames() throws {
    let rpm = try Request.pid(12)
    let bytes = try OBD.payload("7E8 04 41 0C 1A F8 00 00 00", for: rpm)
    XCTAssertEqual(try OBD.decode(12, bytes).0[.rpm], 1726)
    for bad in [
      "7E9 04 41 0C 1A F8", "7E8 04 41 0C 1A", "7E8 04 41 0D 1A F8", "7E8 02 41 ZZ", "",
      "7E8 03 7F 01 22",
    ] {
      XCTAssertThrowsError(try OBD.payload(bad, for: rpm))
    }
    let first = "7E8 10 09 41 8B 01 01 00 00\r"
    let q = try Request.pid(139)
    XCTAssertThrowsError(try OBD.payload(first, for: q))
    XCTAssertThrowsError(try OBD.payload(first + "7E8 22 00 00 00", for: q))
    let status = try OBD.decode(139, OBD.payload(first + "7E8 21 00 00 00", for: q))
    XCTAssertEqual(status.1, true)
    XCTAssertNil(try OBD.decode(139, [0, 1, 0, 0, 0, 0, 0]).1)
    XCTAssertEqual(try OBD.decode(122, [1, 255, 246, 0, 0, 0, 0]).0[.differential], -1)
    XCTAssertEqual(try OBD.decode(124, [3, 25, 0, 24, 0, 0, 0, 0, 0]).0[.inlet], 600)
    XCTAssertEqual(try OBD.codes([2, 0x24, 0x63, 0xC1, 0x23]), ["P2463", "U0123"])
    XCTAssertThrowsError(try OBD.codes([2, 1, 1]))
    XCTAssertEqual(try OBD.payload("7E8 04 42 05 00 50", for: Request.frozen[3]), [80])
  }
  func testQueue() throws {
    let s = try OBD.supported([0, 24, 0, 1], base: 0)
    XCTAssertEqual(s, [12, 13, 32])
    var q = try PollQueue(supported: s)
    let t = Date()
    XCTAssertEqual(q.pop(now: t, periods: [:]), 12)
    XCTAssertEqual(q.pop(now: t, periods: [:]), 13)
    XCTAssertNil(q.pop(now: t, periods: [:]))
    XCTAssertEqual(q.pop(now: t.addingTimeInterval(2), periods: [:]), 12)
    XCTAssertThrowsError(try PollQueue(supported: [13]))
    for id in Request.sensors {
      XCTAssertNotNil(OBD.metrics[id])
      XCTAssertThrowsError(try OBD.decode(id, []))
    }
  }
}
extension CoreTests {
  func testBurn() {
    let t = Date()
    var trip = Trip(start: t, demo: true)
    for i in 0...100 {
      let d = Demo(tick: i)
      let time = t.addingTimeInterval(Double(i))
      trip.record(time, d.values)
      trip.detect(d.active, at: time, values: d.values, engineOff: d.interrupted)
    }
    XCTAssertEqual(trip.burns.map(\.result), [.finished, .interrupted])
    XCTAssertEqual(trip.burns.first?.duration, 31)
    XCTAssertGreaterThan(trip.burns.first!.peak!, 600)
    XCTAssertGreaterThan(trip.burns.first!.distance!, 0)
    trip.detect(true, at: trip.last, values: [:])
    XCTAssertEqual(trip.detect(nil, at: trip.last, values: [:]), .unknown)
    XCTAssertNil(trip.active)
  }
}
extension CoreTests {
  func testArchive() throws {
    let start = Date(timeIntervalSince1970: 0)
    var t = Trip(start: start, demo: false)
    t.record(start.addingTimeInterval(10), [.speed: 72, .rate: 7.2, .rpm: 1600])
    t.record(start.addingTimeInterval(50), [.speed: 72])
    XCTAssertEqual(t.distance, 0.2, accuracy: 0.0001)
    XCTAssertEqual(t.average!, 10, accuracy: 0.001)
    XCTAssertEqual(t.gaps, 1)
    let a = Archive(trip: t, samples: [Sample(time: start, values: [.speed: 72])])
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let restored = try decoder.decode([Archive].self, from: Archive.export([a], csv: false))
    XCTAssertEqual(restored[0].samples[0].values[.speed], 72)
    let text = String(decoding: try Archive.export([a], csv: true), as: UTF8.self)
    for row in text.split(whereSeparator: { $0.isNewline }) {
      XCTAssertEqual(row.split(separator: ",", omittingEmptySubsequences: false).count, 17)
    }
  }
}
extension CoreTests {
  func testSnapshot() throws {
    let t = Date()
    let s = Snapshot(time: t, status: .active, values: [.soot: 53], p: Preferences(), start: t)
    XCTAssertTrue(s.live(at: t))
    XCTAssertFalse(s.live(at: s.expiry))
    XCTAssertFalse(
      Snapshot(time: t, status: .unknown, values: [:], p: Preferences(), start: t).live(at: t))
    XCTAssertEqual(try JSONDecoder().decode(Snapshot.self, from: JSONEncoder().encode(s)), s)
  }
}

@MainActor private final class ScriptAdapter: Adapter {
  var replies: [String]
  var sent = [String]()
  var times = [ContinuousClock.Instant]()
  init(_ replies: [String]) { self.replies = replies }
  func exchange(_ request: Request) async throws -> String {
    sent.append(request.text)
    times.append(.now)
    guard !replies.isEmpty else { throw LinkError.lost }
    return replies.removeFirst()
  }
}
extension CoreTests {
  @MainActor func testAdapterIntegration() async throws {
    let adapter = ScriptAdapter(
      ["ELM327 v1.5"] + Array(repeating: "OK", count: 7) + [
        "7E8 06 41 00 00 18 00 00", "7E8 04 41 0C 0F A0",
      ])
    let channel = Channel(adapter)
    try await channel.initialize()
    let page = try Request.pid(0)
    let capabilities = try await channel.send(page)
    var q = try PollQueue(supported: OBD.supported(OBD.payload(capabilities, for: page), base: 0))
    let id = try XCTUnwrap(q.pop(now: Date(), periods: [:]))
    let rpm = try Request.pid(id)
    let response = try await channel.send(rpm)
    XCTAssertEqual(try OBD.decode(id, OBD.payload(response, for: rpm)).0[.rpm], 1000)
    XCTAssertEqual(adapter.sent.suffix(2), ["0100", "010C"])
    for (a, b) in zip(adapter.times, adapter.times.dropFirst()) {
      XCTAssertGreaterThanOrEqual(b - a, .milliseconds(245))
    }
    do {
      _ = try await channel.send(rpm)
      XCTFail("Disconnect expected")
    } catch LinkError.lost {}
  }
  @MainActor func testRejectUnknownAdapter() async throws {
    let adapter = ScriptAdapter(["?"])
    do {
      try await Channel(adapter).initialize()
      XCTFail("Unexpected adapter")
    } catch LinkError.incompatible {}
    XCTAssertEqual(adapter.sent, ["ATZ"])
  }
  func testEverySensor() throws {
    for id in Request.sensors {
      let accepted = (0...16).filter {
        (try? OBD.decode(id, Array(repeating: 1, count: $0))) != nil
      }
      XCTAssertEqual(accepted.count, 1)
    }
    XCTAssertEqual(try OBD.decode(66, [55, 120]).0[.volts], 14.2)
    XCTAssertEqual(try OBD.decode(35, [0x27, 0x10]).0[.rail], 1000)
    XCTAssertEqual(try OBD.decode(94, [0, 100]).0[.rate], 5)
  }
}
