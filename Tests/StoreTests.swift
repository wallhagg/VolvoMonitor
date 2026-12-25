#if canImport(SwiftData)
  import XCTest
  @testable import MonitorCore

  final class StoreTests: XCTestCase {
    @MainActor func testRecoveredAlarmHasNoAssumedRecoveryReading() async throws {
      let store = try Store(demo: true, inMemory: true)
      let start = Date().addingTimeInterval(-172800)
      var t = Trip(start: start, demo: true)
      let low: Values = [.volts: 11.4]
      _ = t.events?.observe(low, current: low, at: start, preferences: Preferences())
      try store.save(t, sample: Sample(time: start, values: low))
      for _ in 0..<2 {
        let restored = try XCTUnwrap(try store.load(days: 1).first)
        XCTAssertEqual(restored.events?.episodes.first?.end, .recoveredSession)
        XCTAssertNil(restored.events?.episodes.first?.normalAt)
        XCTAssertEqual(restored.gaps, 1)
        XCTAssertTrue(try store.samples(t.id).isEmpty)
      }
    }

    @MainActor func testFuelSummarySurvivesSampleExpiry() async throws {
      let store = try Store(demo: false, inMemory: true)
      let start = Date().addingTimeInterval(-172800)
      var t = Trip(start: start, demo: false)
      let idle: Values = [.speed: 0, .rpm: 810, .rate: 3.6]
      t.record(start + 10, idle)
      t.record(start + 20, [.speed: 36, .rpm: 1500, .rate: 3.6])
      t.closed = true
      try store.save(t, sample: Sample(time: start + 10, values: idle))
      let totals = TripTotals(try store.load(days: 1))
      XCTAssertTrue(try store.samples(t.id).isEmpty)
      XCTAssertEqual(totals.stationarySeconds, 10)
      XCTAssertEqual(totals.stationaryLiters, 0.01)
      XCTAssertEqual(totals.fuelDistancePercent, 100)
      XCTAssertEqual(totals.fuelLiters, 0.02)
    }

    @MainActor func testRetentionSeparationAndRecovery() async throws {
      let demo = try Store(demo: true, inMemory: true)
      let vehicle = try Store(demo: false, inMemory: true)
      let start = Date().addingTimeInterval(-172800)
      var trip = Trip(start: start, demo: true)
      trip.detect(true, at: start, values: [.grams: 22])
      try demo.save(trip, sample: Sample(time: start, values: [.speed: 85]))
      XCTAssertEqual(try demo.samples(trip.id).first?.values[.speed], 85)
      XCTAssertTrue(try vehicle.load(days: 30).isEmpty)
      let restored = try XCTUnwrap(try demo.load(days: 1).first)
      XCTAssertTrue(restored.closed)
      XCTAssertEqual(restored.burns.first?.result, .unknown)
      XCTAssertEqual(restored.gaps, 1)
      XCTAssertTrue(try demo.samples(trip.id).isEmpty)
    }
  }
#endif
#if canImport(SwiftData)
  extension StoreTests {
    @MainActor func testVehicleReportExpiry() async throws {
      let store = try Store(demo: false, inMemory: true)
      var trip = Trip(start: Date().addingTimeInterval(-172800), demo: false)
      trip.closed = true
      trip.vehicleReport = VehicleReport(started: trip.start, transport: .wifi, supported: [12])
      trip.vehicleReport?.calibrationIDs = ["TEST"]
      trip.vehicleReport?.calibrationState = .read
      try store.save(trip, sample: nil)
      let recent = try XCTUnwrap(try store.load(days: 30).first)
      XCTAssertEqual(recent.vehicleReport?.calibrationIDs, ["TEST"])
      let expired = try XCTUnwrap(try store.load(days: 1).first)
      XCTAssertNil(expired.vehicleReport)
      XCTAssertEqual(expired.id, trip.id)
      XCTAssertNil(try store.load(days: 30).first?.vehicleReport)
    }

    @MainActor func testCycleWindowReadsOneSessionWithInclusiveBounds() async throws {
      let store = try Store(demo: true, inMemory: true)
      let t = Date(timeIntervalSince1970: 1_700_000_000)
      let trip = Trip(start: t, demo: true)
      for second in 0...4 {
        try store.save(
          trip,
          sample: Sample(
            time: t.addingTimeInterval(Double(second)), values: [.speed: Double(second)],
            gap: second == 2))
      }
      try store.save(
        Trip(start: t, demo: true),
        sample: Sample(time: t.addingTimeInterval(2), values: [.speed: 999]))
      let data = try await store.samples(
        trip.id, from: t.addingTimeInterval(1), through: t.addingTimeInterval(3))
      XCTAssertEqual(data.map { $0.values[.speed] }, [1, 2, 3])
      XCTAssertTrue(data[1].gap)
    }

    @MainActor func testScanRetentionPreservesSessionCodes() async throws {
      let store = try Store(demo: true, inMemory: true)
      let time = Date().addingTimeInterval(-172800)
      var t = Trip(start: time, demo: true)
      t.keep(try XCTUnwrap(Demo(tick: 70).diagnosticScan(at: time)))
      t.closed = true
      try store.save(t, sample: nil)
      XCTAssertEqual(try store.load(days: 30).first?.scans?.first?.freeze[.rpm], 2000)
      let old = try XCTUnwrap(try store.load(days: 1).first)
      XCTAssertNil(old.scans)
      XCTAssertNil(old.freezeCode)
      XCTAssertTrue(old.freeze.isEmpty)
      XCTAssertEqual(old.faults.first?.code, "P0401")
      XCTAssertNil(try store.load(days: 30).first?.scans)
    }

    @MainActor func testBackgroundExport() async throws {
      let store = try Store(demo: true, inMemory: true)
      let trip = Trip(start: Date(), demo: true)
      try store.save(trip, sample: Sample(time: trip.start, values: [.rpm: 900]))
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
      defer { try? FileManager.default.removeItem(at: url) }
      try await store.export(trips: [trip], csv: true, to: url)
      XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains(",rpm,900.0,rpm"))
    }
  }
#endif
