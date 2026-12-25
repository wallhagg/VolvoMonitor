import XCTest

@testable import MonitorCore

final class TripAnalysisTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_735_689_600)  // 2025-01-01 UTC
  private var calendar: Calendar {
    var c = Calendar(identifier: .iso8601)
    c.timeZone = TimeZone(secondsFromGMT: 0)!
    return c
  }
  private func trip(_ offset: Double = 0, demo: Bool = false) -> Trip {
    var t = Trip(start: start.addingTimeInterval(offset), demo: demo)
    t.closed = true
    return t
  }
  private func analyze(
    _ trips: [Trip], _ period: CycleAnalysis.Period = .all, _ filter: TripAnalysis.Filter = .all
  ) -> TripAnalysis {
    TripAnalysis(
      trips, demo: false, period: period, anchor: start, filter: filter, calendar: calendar)
  }
  func testStationaryRequiresRunningEngineAndSpeed() throws {
    var t = trip()
    let idle: Values = [.speed: 0, .rpm: 820, .rate: 3.6]
    t.record(start, idle)
    XCTAssertFalse(t.fuelMeasured)
    t.record(start + 10, idle)
    t.record(start + 20, [.rpm: 820, .speed: 0])
    t.record(start + 30, [.rpm: 820, .rate: 3.6])
    t.record(start + 40, [.speed: 0])
    t.record(start + 50, [.rpm: 0, .speed: 0])
    t.record(start + 66, idle)
    t.record(start + 64, idle)
    let totals = TripTotals([t])
    XCTAssertEqual(totals.gaps, 1)
    XCTAssertEqual(totals.stationarySeconds, 20)
    XCTAssertEqual(totals.stationaryFuelSeconds, 10)
    XCTAssertEqual(totals.stationaryLiters, 0.01)
    XCTAssertNil(totals.fuelDistancePercent)
    XCTAssertNil(totals.litersPer100Km)
    XCTAssertEqual(totals.fuelLiters, 0.01)
    XCTAssertEqual(
      try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(t)).fuelObservation?
        .pairedSeconds, 10)
  }
  func testDistanceWeightingPartialCoverageAndSpeed() throws {
    var a = trip()
    var b = trip(100)
    var c = trip(200)
    a.record(a.last + 10, [.speed: 36, .rate: 3.6])
    b.record(b.last + 10, [.speed: 108, .rate: 5.4])
    b.record(b.last + 10, [.speed: 0, .rate: 1.8, .rpm: 810])
    c.record(c.last + 10, [.speed: 36])
    let t = TripTotals([a, b, c])
    XCTAssertEqual(t.sessionsWithSpeed, 3)
    XCTAssertEqual(t.sessionsWithFuel, 2)
    XCTAssertEqual(t.fuelDistancePercent, 80)
    XCTAssertEqual(t.averageKmh, 45)
    XCTAssertEqual(t.drivingSeconds, 30)
    XCTAssertEqual(try XCTUnwrap(t.litersPer100Km), 7.5, accuracy: 0.00001)
    XCTAssertEqual(try XCTUnwrap(t.cost(pricePerLiter: " 6,50 ")), 0.195, accuracy: 0.000001)
    XCTAssertEqual(t.cost(pricePerLiter: "6.50"), t.cost(pricePerLiter: "6,50"))
    for bad in ["", " ", "0", "-3", "1,0.0", "1e3", "NaN", "Inf", "2 zł", "."] {
      XCTAssertNil(t.cost(pricePerLiter: bad))
    }
    XCTAssertEqual(TripAnalysis.volume(3.78541, imperial: true), "1.000 US gal")
    XCTAssertEqual(TripAnalysis.volume(nil, imperial: false), "—")
  }
  func testUnknownAndMeasuredZero() {
    var a = trip()
    a.record(a.last + 15, [.rpm: 840, .rate: 1])
    XCTAssertNil(TripTotals([a]).distanceKm)
    XCTAssertNil(TripTotals([a]).stationarySeconds)
    a.record(a.last + 15, [.rpm: 840, .speed: 36])
    let speedOnly = TripTotals([a])
    XCTAssertNil(speedOnly.fuelLiters)
    XCTAssertNil(speedOnly.cost(pricePerLiter: "6"))
    XCTAssertEqual(speedOnly.fuelDistancePercent, 0)
    XCTAssertEqual(speedOnly.stationarySeconds, 0)
    a.record(a.last + 15, [.rpm: 840, .speed: 0, .rate: 0])
    let zero = TripTotals([a])
    XCTAssertEqual(zero.sessionsWithFuel, 1)
    XCTAssertEqual(zero.stationaryLiters, 0)
    XCTAssertEqual(zero.cost(pricePerLiter: "6"), 0)
    XCTAssertNil(zero.litersPer100Km)
    a.record(a.last + 15, [.rpm: 840, .speed: 36, .rate: 0])
    XCTAssertEqual(TripTotals([a]).litersPer100Km, 0)
  }
  func testLegacySessionsKeepOnlyKnownIntegrals() throws {
    func legacy(_ t: Trip) throws -> Trip {
      var object = try XCTUnwrap(
        JSONSerialization.jsonObject(with: JSONEncoder().encode(t)) as? [String: Any])
      object.removeValue(forKey: "fuelObservation")
      return try JSONDecoder().decode(
        Trip.self, from: JSONSerialization.data(withJSONObject: object))
    }
    var a = trip()
    a.record(a.last + 10, [.rpm: 820, .speed: 0, .rate: 0])
    XCTAssertFalse(try legacy(a).fuelMeasured)
    a.record(a.last + 10, [.rpm: 1200, .speed: 36, .rate: 3.6])
    let old = try legacy(a)
    XCTAssertTrue(old.fuelMeasured)
    XCTAssertNil(TripTotals([old]).stationarySeconds)
    let t = TripTotals([old, a])
    XCTAssertEqual(t.sessionsWithIdleData, 1)
    XCTAssertEqual(t.stationarySeconds, 10)
    XCTAssertEqual(t.fuelLiters, 0.02)
  }
  func testCalendarBoundariesGroupingAndIsolation() {
    var open = trip()
    open.closed = false
    let day = 86400.0
    let history = [
      open, trip(0, demo: true), trip(-1), trip(), trip(1), trip(day), trip(31 * day - 1),
      trip(31 * day),
    ]
    let january = analyze(history, .month)
    XCTAssertEqual(january.range?.end, start + 31 * day)
    XCTAssertEqual(january.totals.sessions, 4)
    XCTAssertEqual(january.buckets.map { $0.totals.sessions }, [2, 1, 1])
    XCTAssertEqual(january.trips.last?.start, start)
    XCTAssertEqual(analyze(history, .week).trips.count, 4)
    XCTAssertEqual(analyze(history, .year).buckets.map { $0.totals.sessions }, [4, 1])
    XCTAssertEqual(analyze(history).buckets.map { $0.totals.sessions }, [1, 5])
    XCTAssertTrue(analyze([open]).buckets.isEmpty)
  }
  func testFiltersAndPrivateExport() throws {
    var a = trip()
    var b = trip(100)
    a.record(start + 10, [.speed: 36, .rate: 3.6])
    a.detect(true, at: start, values: [:])
    a.detect(false, at: start + 10, values: [:])
    b.gaps = 2
    b.faults = [Fault(category: "stored", code: "P0401", time: b.last)]
    let history = [a, b]
    for f in [TripAnalysis.Filter.withFuel, .withDPF] {
      XCTAssertEqual(analyze(history, .all, f).trips.map(\.id), [a.id])
    }
    for f in [TripAnalysis.Filter.withoutFuel, .withDTC, .withGaps] {
      XCTAssertEqual(analyze(history, .all, f).trips.map(\.id), [b.id])
    }
    XCTAssertEqual(TripTotals(history).finishedCycles, 1)
    let report = TripReport(analyze(history, .month, .withDTC))
    let csv = String(decoding: try report.export(csv: true), as: UTF8.self)
    let rows = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }
    XCTAssertEqual(rows.map { $0.components(separatedBy: ",").count }, [18, 18])
    XCTAssertEqual(rows.last?.components(separatedBy: ",")[9], "")
    let data = try report.export(csv: false)
    for text in [csv, String(decoding: data, as: UTF8.self)] {
      XCTAssertFalse(text.contains("P0401"))
      XCTAssertFalse(text.contains(b.id.uuidString))
      XCTAssertFalse(text.contains("price"))
      XCTAssertFalse(text.contains("vehicleReport"))
    }
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    XCTAssertEqual((json["rows"] as? [Any])?.count, 1)
    XCTAssertEqual((json["totals"] as? [String: Any])?["sessionsWithCodes"] as? Int, 1)
  }
}
