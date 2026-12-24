#if canImport(SwiftData)
  import XCTest
  @testable import MonitorCore

  final class StoreTests: XCTestCase {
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
