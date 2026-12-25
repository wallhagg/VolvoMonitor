import XCTest

@testable import MonitorCore

final class CycleTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_704_067_200)
  private func session(
    _ offset: Double, mileage: Double?, result: Regen = .finished, full: Bool = true
  ) -> Trip {
    let date = start.addingTimeInterval(offset)
    var trip = Trip(start: date.addingTimeInterval(-2), demo: false)
    if full { trip.detect(false, at: trip.start, values: [:]) }
    var v = Values()
    v[.odometer] = mileage
    trip.detect(true, at: date, values: v, activeType: false)
    if result != .active {
      trip.detect(
        result == .unknown ? nil : false, at: date.addingTimeInterval(10), values: v,
        engineOff: result == .interrupted)
    }
    return trip
  }

  func testPartialAndLegacyRecordsStayVisibleOutsideMean() throws {
    let partial = session(40, mileage: 104, full: false)
    var old = session(20, mileage: 102)
    old.burns[0].observedStart = nil
    let restored = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(old))
    let analysis = CycleAnalysis(trips: [session(0, mileage: 100), partial, restored])
    XCTAssertEqual(analysis.filtered(.finished).count, 3)
    XCTAssertEqual(analysis.cycles.map { $0.burn.observedStart }, [false, nil, true])
    XCTAssertEqual(analysis.durations, [10])
    XCTAssertTrue(analysis.intervals.isEmpty)
  }
  func testMissingOrStaleStatusBreaksStartEvidence() {
    var trip = Trip(start: start, demo: false)
    trip.detect(false, at: start, values: [:])
    trip.detect(true, at: start.addingTimeInterval(16), values: [:])
    XCTAssertEqual(trip.active?.observedStart, false)
    trip.detect(false, at: start.addingTimeInterval(18), values: [:])
    trip.detect(nil, at: start.addingTimeInterval(20), values: [:])
    trip.detect(true, at: start.addingTimeInterval(21), values: [:])
    XCTAssertEqual(trip.active?.observedStart, false)
  }
  func testMixedTypeAndPressurePeaks() throws {
    var trip = Trip(start: start, demo: false)
    trip.detect(false, at: start, values: [:])
    trip.detect(
      true, at: start.addingTimeInterval(1), values: [.differential: -2], activeType: false)
    XCTAssertEqual(trip.active?.peakPressure, -2)
    trip.record(
      start.addingTimeInterval(3), [.differential: 0, .inlet: 578, .outlet: 611, .egt1: 780])
    trip.detect(true, at: start.addingTimeInterval(4), values: [:], activeType: true)
    trip.detect(true, at: start.addingTimeInterval(6), values: [:], activeType: false)
    trip.record(start.addingTimeInterval(7), [.differential: -1])
    let burn = try XCTUnwrap(trip.active)
    XCTAssertEqual(burn.observedStart, true)
    XCTAssertEqual(burn.peakPressure, 0)
    XCTAssertEqual(burn.peak, 611)
    XCTAssertEqual(burn.kind, .regenMixed)
  }
  func testIntervalsExcludeMissingOdometerRollbacksAndInterruptedCycles() {
    let history = [
      session(0, mileage: 100), session(50, mileage: 150), session(100, mileage: nil),
      session(150, mileage: 300), session(200, mileage: 299),
      session(250, mileage: 350, result: .interrupted),
      session(300, mileage: 400), session(350, mileage: 500, result: .unknown),
      session(400, mileage: 600),
    ]
    let a = CycleAnalysis(trips: history.reversed())
    XCTAssertEqual(a.intervals, [50])
    XCTAssertEqual(a.filtered(.unknown).count, 1)
    XCTAssertEqual(a.filtered(.interrupted).count, 1)
    XCTAssertEqual(a.durations.count, 7)
    XCTAssertEqual(CycleAnalysis.mean(a.durations), 10)
    XCTAssertNil(CycleAnalysis.mean([]))
  }
  func testCalendarBoundariesAndOrder() {
    var cal = Calendar(identifier: .iso8601)
    cal.timeZone = TimeZone(secondsFromGMT: 0)!
    let day = 86400.0
    let trips = [
      session(7 * day, mileage: 3), session(-1, mileage: 0), session(0, mileage: 1),
      session(31 * day, mileage: 4), session(2 * day, mileage: 2),
    ]
    let week = CycleAnalysis(trips: trips, period: .week, anchor: start, calendar: cal)
    XCTAssertEqual(week.cycles.map { $0.burn.mileage }, [2, 1])
    XCTAssertEqual(
      CycleAnalysis(trips: trips, period: .month, anchor: start, calendar: cal).cycles.count, 3)
    XCTAssertEqual(
      CycleAnalysis(trips: trips, period: .year, anchor: start, calendar: cal).cycles.count, 4)
  }
  func testDedicatedExportExcludesPrivateDataAndOpenCycles() throws {
    var trip = session(0, mileage: 0)
    trip.vehicleReport = VehicleReport(started: start, transport: .wifi, supported: [12])
    trip.vehicleReport?.calibrationIDs = ["SECRET"]
    trip.faults.append(Fault(category: "03", code: "P0401", time: start))
    let cycles = CycleAnalysis(trips: [trip, session(20, mileage: 50, result: .active)]).cycles
    let data = try CycleExport.data(cycles, csv: false)
    let rows = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [[String: Any]])
    XCTAssertEqual(rows.count, 1)
    XCTAssertEqual(rows.first?["startKm"] as? Double, 0)
    XCTAssertEqual(rows.first?["observedStart"] as? Bool, true)
    XCTAssertEqual(rows.first?["kind"] as? String, "regenPassive")
    XCTAssertNil(rows.first?["peakDifferentialMbar"])
    let csv = String(decoding: try CycleExport.data(cycles, csv: true), as: UTF8.self)
    let lines = csv.components(separatedBy: "\r\n")
    XCTAssertEqual(lines.count, 3)
    XCTAssertEqual(lines[0].components(separatedBy: ",").count, 17)
    XCTAssertEqual(lines[1].components(separatedBy: ",").count, 17)
    XCTAssertTrue(lines[1].hasSuffix(",,,,,,"))
    for forbidden in ["P0401", "SECRET", trip.id.uuidString, "vehicleReport", "calibrationIDs"] {
      XCTAssertFalse(csv.contains(forbidden))
      XCTAssertFalse(String(decoding: data, as: UTF8.self).contains(forbidden))
    }
  }
  func testTraceBoundsUnitsAndGaps() throws {
    func sample(_ t: Double, _ value: Double?, gap: Bool = false) -> Sample {
      Sample(time: start.addingTimeInterval(t), values: value.map { [.inlet: $0] } ?? [:], gap: gap)
    }
    let samples = [
      sample(-5, 300), sample(0, 0), sample(2, 10), sample(4, nil), sample(6, 20),
      sample(7, 40, gap: true), sample(8, 50), sample(25, 60), sample(30, 70),
    ]
    let points = Trace.points(
      samples, metric: .inlet, start: start, end: start.addingTimeInterval(25), imperial: true)
    XCTAssertEqual(points.map(\.seconds), [0, 2, 6, 8, 25])
    XCTAssertEqual(points.map(\.segment), [0, 0, 1, 2, 3])
    XCTAssertEqual(points.first?.value, 32)
    XCTAssertEqual(points.last?.raw, 60)
    XCTAssertEqual(Metric.speed.converted(1.609344, imperial: true)?.value, 1)
    XCTAssertNil(Metric.average.converted(0, imperial: true))
  }
  func testDemoCycleAnalysis() throws {
    var trip = Trip(start: start, demo: true)
    for tick in 0...100 {
      let d = Demo(tick: tick)
      let date = start.addingTimeInterval(Double(tick))
      trip.record(date, d.values)
      trip.detect(
        d.active, at: date, values: d.values, engineOff: d.interrupted,
        activeType: d.active ? true : nil)
    }
    let analysis = CycleAnalysis(trips: [trip])
    XCTAssertEqual(analysis.durations, [31])
    XCTAssertEqual(analysis.filtered(.interrupted).count, 1)
    XCTAssertTrue(
      analysis.cycles.allSatisfy { $0.burn.peakPressure != nil && $0.burn.kind == .regenActive })
  }
}
