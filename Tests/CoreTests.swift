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
  func exchange(_ transmission: Transmission) async throws -> String {
    sent.append(String(decoding: transmission.bytes.dropLast(), as: UTF8.self))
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
    let capabilities = try await channel.initialize()
    var q = try PollQueue(supported: capabilities)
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

extension CoreTests {
  func testExactReadOnlyPolicy() throws {
    // Independent review list. Any newly allowed request needs an explicit test change.
    let allowed = Set(
      """
      ATZ ATE0 ATL0 ATS1 ATH1 ATSP6 ATCAF1 ATCRA7E8
      0100 0120 0140 0160 0180 01A0
      0104 0105 010B 010C 010D 010F 0110 011F 0123 012C 0133 0142 0146 0149
      015C 015E 0169 016D 0170 0178 017A 017C 018B 01A6
      020200 020C00 020D00 020500 020400 03 07 0A 0900 0904
      """.split(whereSeparator: { $0.isWhitespace }).map(String.init))
    let reads = try (Request.pages + Request.sensors).map(Request.pid)
    let all =
      Request.setup + Request.faults + Request.frozen + reads + [
        Request.calibrationSupport, Request.calibrationID,
      ]
    XCTAssertEqual(Set(all.map(\.text)), allowed)
    for r in all {
      XCTAssertEqual(try r.wire(), Data((r.text + "\r").utf8))
      for suffix in ["\r", "\n04", "\0", " ", ";04", ">", "\u{2028}"] {
        XCTAssertFalse(Request.approved(r.text + suffix))
      }
    }
    for i in 0...65535 {
      let command = String(format: "%04X", i)
      if Request.approved(command) != allowed.contains(command) {
        XCTFail(command)
        break
      }
    }
    for i in 0...255 {
      let command = String(format: "%02X", i)
      XCTAssertEqual(Request.approved(command), allowed.contains(command))
    }
    for forbidden in [
      "220000", "22D941", "22D9DC", "22D9E4", "22D96D", "2EF190", "310100", "1003", "2701",
      "ATSH7DF", "ATMA", "ATCRA", "04",
    ] {
      XCTAssertFalse(Request.approved(forbidden))
    }
  }

  @MainActor func testECUGateAndDisconnect() async throws {
    let adapter = ScriptAdapter(
      ["ATZ\rELM327 v2.2", "ATE0\rOK"] + Array(repeating: "OK", count: 6) + [
        "7E8 06 41 00 00 18 00 00", "NO DATA",
      ])
    let channel = Channel(adapter)
    let speed = try Request.pid(13)
    do {
      _ = try await channel.send(speed)
      XCTFail()
    } catch LinkError.denied {}
    XCTAssertTrue(adapter.sent.isEmpty)
    let bitmap = try await channel.initialize()
    XCTAssertEqual(bitmap, [12, 13])
    for denied in [try Request.pid(139), try Request.pid(32), Request.setup[0]] {
      do {
        _ = try await channel.send(denied)
        XCTFail()
      } catch LinkError.denied {}
    }
    do {
      try await channel.initialize()
      XCTFail()
    } catch LinkError.denied {}
    _ = try await channel.send(speed)
    do {
      _ = try await channel.send(speed)
      XCTFail()
    } catch LinkError.denied {}
    do {
      _ = try await channel.send(Request.pid(12))
      XCTFail()
    } catch LinkError.lost {}
    do {
      _ = try await channel.send(Request.faults[0])
      XCTFail()
    } catch LinkError.denied {}
    XCTAssertEqual(adapter.sent, Request.setup.map(\.text) + ["0100", "010D", "010C"])
  }

  @MainActor func testNoCANOnAmbiguousSetup() async throws {
    let adapter = ScriptAdapter(["ELM327 v2.1", "ERROR\rOK"])
    do {
      try await Channel(adapter).initialize()
      XCTFail()
    } catch LinkError.incompatible {}
    XCTAssertEqual(adapter.sent, ["ATZ", "ATE0"])
  }
  @MainActor func testCancellationBeforeWrite() async throws {
    let adapter = ScriptAdapter([])
    let channel = Channel(adapter)
    let worker = Task { try await channel.initialize() }
    worker.cancel()
    do {
      _ = try await worker.value
      XCTFail()
    } catch is CancellationError {}
    XCTAssertTrue(adapter.sent.isEmpty)
  }
  func testRejectOversizedAndMixedStreams() throws {
    var p = Prompt()
    XCTAssertThrowsError(try p.receive(Data(repeating: 65, count: 4097)))
    let query = try Request.pid(139)
    for text in [
      "7E8 10 09 41 8B 01 01 00 00\r7E9 21 00 00 00",
      "7E8 10 09 41 8B 01 01 00 00\r7E8 21 00 00",
      "7E8 10 09 41 8B 01 01 00 00\r7E8 21 00 00 00\r7E8 21 00 00 00",
      "7E8 1F FF 41 8B 01 01 00 00",
    ] {
      XCTAssertThrowsError(try OBD.payload(text, for: query))
    }
  }
}

extension CoreTests {
  func testConfirmStopSuppressesOtherReads() throws {
    var queue = try PollQueue(supported: [12, 13, 139])
    let now = Date()
    XCTAssertEqual(queue.pop(now: now, periods: [:]), 12)
    queue.observe(rpm: 0)
    XCTAssertNil(queue.pop(now: now.addingTimeInterval(1), periods: [:]))
    XCTAssertEqual(queue.pop(now: now.addingTimeInterval(2), periods: [:]), 12)
    queue.observe(rpm: 800)
    XCTAssertEqual(queue.pop(now: now.addingTimeInterval(2), periods: [:]), 13)
    for _ in 1...3 { queue.observe(rpm: 0) }
    XCTAssertTrue(queue.stopped)
    XCTAssertNil(queue.pop(now: now.addingTimeInterval(30), periods: [:]))
  }

  func testOdometerAndExportedBurn() throws {
    let t = Date()
    var trip = Trip(start: t, demo: false)
    XCTAssertNil(trip.measuredDistance)
    XCTAssertEqual(trip.detect(true, at: t, values: [.odometer: 100, .inlet: 643]), .active)
    let end = t.addingTimeInterval(60)
    XCTAssertEqual(trip.detect(false, at: end, values: [.odometer: 101]), .finished)
    let burn = try XCTUnwrap(trip.burns.first)
    XCTAssertEqual(burn.peak, 643)
    XCTAssertEqual(burn.distanceSince(at: 103), 2)
    XCTAssertNil(burn.distanceSince(at: 99))
    let archive = Archive(trip: trip, samples: [])
    let json = try Archive.export([archive], csv: false)
    let rows = try XCTUnwrap(try JSONSerialization.jsonObject(with: json) as? [[String: Any]])
    let metrics = try XCTUnwrap(rows[0]["burnMetrics"] as? [[String: Any]])
    XCTAssertEqual(metrics.first?["confidence"] as? String, "directFlag")
    XCTAssertEqual(metrics.first?["durationSeconds"] as? Double, 60)
  }
}

extension CoreTests {
  func testStreamingExports() throws {
    let trips = (0..<3).map { Trip(start: Date(timeIntervalSince1970: Double($0)), demo: true) }
    func load(_ trip: Trip) -> Archive {
      Archive(
        trip: trip,
        samples: Array(
          repeating: Sample(time: trip.start, values: Demo(tick: 30).values), count: 120))
    }
    var chunks = [Data]()
    try Archive.stream(trips, csv: true, fetch: load) { chunks.append($0) }
    XCTAssertGreaterThan(chunks.count, 1)
    XCTAssertLessThan(chunks.map(\.count).max()!, 257 * 1024)
    let csv = String(decoding: chunks.flatMap { $0 }, as: UTF8.self)
    XCTAssertEqual(csv.components(separatedBy: "session,demo").count, 2)
    XCTAssertEqual(csv.components(separatedBy: ",trip,").count, 4)
    var data = Data()
    try Archive.stream(trips, csv: false, fetch: load) { data.append($0) }
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    XCTAssertEqual(try decoder.decode([Archive].self, from: data).map(\.trip.id), trips.map(\.id))
    XCTAssertEqual(try Archive.export([], csv: false), Data("[]".utf8))
    XCTAssertThrowsError(
      try Archive.stream(trips, csv: true, fetch: load) { _ in
        throw CocoaError(.fileWriteOutOfSpace)
      })
  }
}

extension CoreTests {
  func testBoostPairAndPartialSupport() throws {
    var bytes: [UInt8] = [3, 0x19, 0, 0x12, 0xC0, 0, 0, 0, 0, 0]
    let full = try OBD.decode(112, bytes).0
    XCTAssertEqual(full[.boostTarget], 2)
    XCTAssertEqual(full[.boostActual], 1.5)
    XCTAssertEqual(full[.boostDeviation], -0.5)
    XCTAssertNil(full[.boost])
    for mask: UInt8 in [0, 1, 2, 0xFC] {
      bytes[0] = mask
      let v = try OBD.decode(112, bytes).0
      XCTAssertNil(v[.boostDeviation])
      XCTAssertEqual(v[.boostTarget] != nil, mask == 1)
      XCTAssertEqual(v[.boostActual] != nil, mask == 2)
    }
  }

  func testIndependentExhaustSensors() throws {
    let bytes = try OBD.payload(
      "7E8 10 0B 41 78 09 19 00 01\r7E8 21 00 01 00 01 90", for: Request.pid(120))
    let v = try OBD.decode(120, bytes).0
    XCTAssertEqual(v, [.egt1: 600, .egt4: 0])
    XCTAssertThrowsError(try OBD.decode(120, Array(bytes.dropLast())))
    XCTAssertEqual(try OBD.decode(120, [6, 0, 0, 0, 0, 1, 144, 0, 0]).0, [.egt2: -40, .egt3: 0])
  }

  func testRegenerationTypeAndIntervals() throws {
    var report = VehicleReport(started: Date(), transport: .ble, supported: [139])
    for (support, bits, type) in [
      (0x73, 3, true as Bool?), (0x73, 1, false), (0x71, 3, nil), (0x72, 3, nil), (0x73, 2, nil),
    ] {
      let bytes: [UInt8] = [UInt8(support), UInt8(bits), 255, 1, 44, 2, 0]
      let (v, flag) = try OBD.decode(139, bytes)
      report.record(139, bytes: bytes, fields: v, flag: flag, at: Date())
      XCTAssertEqual(report.observation(139)?.activeType, type)
      XCTAssertEqual(v, [.trigger: 100, .intervalMinutes: 300, .interval: 512])
    }
    XCTAssertTrue(try OBD.decode(139, [3, 1, 255, 1, 44, 2, 0]).0.isEmpty)
  }

  func testReportDistinguishesZeroFromMissingAndFailure() throws {
    let now = Date(timeIntervalSince1970: 12345)
    var report = VehicleReport(started: now, transport: .wifi, supported: [124, 12, 139])
    XCTAssertEqual(report.outcome(120), .notAdvertised)
    XCTAssertEqual(report.outcome(124), .waitingForPID)
    let bytes: [UInt8] = [1, 1, 144, 1, 144, 0, 0, 0, 0]
    let v = try OBD.decode(124, bytes).0
    report.record(124, bytes: bytes, fields: v, flag: nil, at: now)
    XCTAssertEqual(report.outcome(124, metric: .inlet), .observedPID)
    XCTAssertEqual(report.outcome(124, metric: .outlet), .missingField)
    XCTAssertEqual(report.observation(124)?.fields["inlet"], 0)
    report.record(139, bytes: [0, 1, 0, 0, 0, 0, 0], fields: [:], flag: nil, at: now)
    XCTAssertEqual(report.outcome(139, flag: true), .missingField)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let restored = try decoder.decode(VehicleReport.self, from: report.export())
    XCTAssertFalse(restored.manufacturerVerified)
    XCTAssertEqual(restored.advertised, [12, 124, 139])
    XCTAssertEqual(restored.observation(124)?.payload, "01 01 90 01 90 00 00 00 00")
    report.failed(124, noData: true, at: now)
    XCTAssertNil(report.observation(124)?.payload)
    XCTAssertEqual(report.outcome(124, metric: .inlet), .noDataPID)
    report.failed(124, noData: false, at: now)
    XCTAssertEqual(report.outcome(124), .invalidPID)
  }

  func testLegacyTripAndReportRoundTrip() throws {
    var trip = Trip(start: Date(), demo: false)
    let old = try JSONEncoder().encode(trip)
    XCTAssertFalse(String(decoding: old, as: UTF8.self).contains("vehicleReport"))
    XCTAssertNil(try JSONDecoder().decode(Trip.self, from: old).vehicleReport)
    trip.vehicleReport = VehicleReport(started: trip.start, transport: .ble, supported: [12])
    trip.vehicleReport?.calibrationIDs = ["TEST"]
    let encoded = try JSONEncoder().encode(trip)
    XCTAssertEqual(
      try JSONDecoder().decode(Trip.self, from: encoded).vehicleReport?.calibrationIDs, ["TEST"])
  }

  func testCalibrationRecords() throws {
    let record = Array("ABCDEFGHIJKLMNOP".utf8)
    let padded: [UInt8] = [65, 66] + Array(repeating: 0, count: 14)
    XCTAssertEqual(try OBD.calibrationIDs([2] + record + padded), ["ABCDEFGHIJKLMNOP", "AB"])
    for malformed: [UInt8] in [
      [], [0], [1] + [65], [2] + record, [1] + Array(repeating: 0, count: 16),
      [1, 65, 0, 66] + Array(repeating: 0, count: 13), [1, 10] + record.dropLast(),
    ] {
      XCTAssertThrowsError(try OBD.calibrationIDs(malformed))
    }
    XCTAssertFalse(Request.approved("0902"))
  }

  @MainActor func testCalibrationRequiresRequestAndBitmap() async throws {
    let adapter = ScriptAdapter(
      ["ELM327 v2.1"] + Array(repeating: "OK", count: 7) + [
        "7E8 06 41 00 00 10 00 00", "7E8 06 49 00 10 00 00 00",
        "7E8 10 13 49 04 01 41 42 43\r7E8 21 44 45 46 47 48 49 4A\r7E8 22 4B 4C 4D 4E 4F 50",
      ])
    let channel = Channel(adapter)
    do {
      _ = try await channel.calibration()
      XCTFail()
    } catch LinkError.denied {}
    try await channel.initialize()
    for r in [Request.calibrationSupport, .calibrationID] {
      do {
        _ = try await channel.send(r)
        XCTFail()
      } catch LinkError.denied {}
    }
    XCTAssertEqual(adapter.sent.last, "0100")
    let ids = try await channel.calibration()
    XCTAssertEqual(ids, ["ABCDEFGHIJKLMNOP"])
    do {
      _ = try await channel.calibration()
      XCTFail()
    } catch LinkError.denied {}
    XCTAssertEqual(adapter.sent, Request.setup.map(\.text) + ["0100", "0900", "0904"])
  }

  @MainActor func testNoCalibrationWhenUnsupported() async throws {
    let adapter = ScriptAdapter(
      ["ELM327 v2.1"] + Array(repeating: "OK", count: 7) + [
        "7E8 06 41 00 00 10 00 00", "7E8 06 49 00 40 00 00 00",
      ])
    let channel = Channel(adapter)
    try await channel.initialize()
    do {
      _ = try await channel.calibration()
      XCTFail()
    } catch LinkError.notAdvertised {}
    XCTAssertEqual(adapter.sent, Request.setup.map(\.text) + ["0100", "0900"])
  }
}

extension CoreTests {
  @MainActor func testChangingRPMWithInvalidOptionalReading() async throws {
    let adapter = ScriptAdapter(
      ["ELM327 v1.5"] + Array(repeating: "OK", count: 7) + [
        "7E8 06 41 00 10 18 00 00", "7E8 04 41 0C 0C 80",
        "7E8 04 41 04 FF 00", "7E8 04 41 0C 27 10", "7E8 03 41 0D 00",
      ])
    let channel = Channel(adapter)
    let supported = try await channel.initialize()
    XCTAssertEqual(supported, [4, 12, 13])
    guard case .sample(_, let idle, _) = try await channel.readSensor(12) else {
      return XCTFail("Missing idle RPM")
    }
    XCTAssertEqual(idle[.rpm], 800)
    guard case .unavailable(false) = try await channel.readSensor(4) else {
      return XCTFail("Wrong length must not become a measurement")
    }
    do {
      _ = try await channel.send(Request.pid(4))
      XCTFail("Skipped PID still allowed")
    } catch LinkError.denied {}
    guard case .sample(_, let higher, _) = try await channel.readSensor(12),
      case .sample(_, let speed, _) = try await channel.readSensor(13)
    else { return XCTFail("Other gauges should keep updating") }
    XCTAssertEqual(higher[.rpm], 2500)
    XCTAssertEqual(speed[.speed], 0)
    XCTAssertEqual(adapter.sent.suffix(4), ["010C", "0104", "010C", "010D"])
  }

  @MainActor func testLiveReadRejectsWrongECUAndInvalidRPM() async throws {
    for (pid, raw) in [(13, "7E9 03 41 0D 00"), (12, "7E8 03 41 0C 00"), (12, "NO DATA")] {
      let adapter = ScriptAdapter(
        ["ELM327 v1.5"] + Array(repeating: "OK", count: 7) + [
          "7E8 06 41 00 00 18 00 00", raw,
        ])
      let channel = Channel(adapter)
      try await channel.initialize()
      do {
        _ = try await channel.readSensor(pid)
        XCTFail("Expected failure for \(raw)")
      } catch let error as LinkError {
        XCTAssertEqual(error, raw == "NO DATA" ? .unsupported : .malformed)
      }
      do {
        _ = try await channel.readSensor(13)
        XCTFail("Invalid session reused")
      } catch LinkError.denied {}
      XCTAssertEqual(adapter.sent.count, 10)
    }
  }

  func testMonitoringIssueSurvivesReconnectAndExportsNoTelemetry() throws {
    let now = Date()
    var trip = Trip(start: now, demo: false)
    trip.vehicleReport = VehicleReport(started: now, transport: .ble, supported: [12])
    trip.vehicleReport?.calibrationIDs = ["PRIVATE"]
    trip.vehicleReport?.record(12, bytes: [39, 16], fields: [.rpm: 2500], flag: nil, at: now)
    var link = LinkDetail()
    link.service = GATT.vgate.service
    link.step = .adapterReply
    trip.vehicleReport?.lastIssue = MonitoringIssue(
      mode: .ble, effect: .monitoringInterrupted, link: link, reason: "checkTimeout", at: now)
    let newTrip = Trip(start: now.addingTimeInterval(10), demo: false)
    let saved = try JSONEncoder().encode([newTrip, trip])
    let history = try JSONDecoder().decode([Trip].self, from: saved)
    let issue = try XCTUnwrap(history.lazy.compactMap { $0.vehicleReport?.lastIssue }.first)
    let json = try XCTUnwrap(
      JSONSerialization.jsonObject(with: issue.export()) as? [String: String])
    XCTAssertEqual(
      json,
      [
        "mode": "ble", "effect": "monitoringInterrupted", "step": "adapterReply",
        "service": "18F0", "reason": "checkTimeout",
      ])
  }
}
