import XCTest

@testable import MonitorCore

final class DTCScanTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_700_000_000)
  private func scan(_ tick: Int) throws -> DTCScan {
    try XCTUnwrap(Demo(tick: tick).diagnosticScan(at: start.addingTimeInterval(Double(tick))))
  }

  func testOrderAndFreezeGate() throws {
    var s = DTCScan(at: start, demo: false)
    XCTAssertThrowsError(try s.receive("NO DATA", for: .calibrationID, at: start))
    XCTAssertThrowsError(try s.receive("NO DATA", for: Request.frozen[1], at: start))
    XCTAssertTrue(s.responses.isEmpty)
    var sent = [String]()
    for raw in ["7E8 02 43 00", "7E8 02 47 00", "7E8 02 4A 00", "7E8 05 42 02 00 00 00"] {
      let r = try XCTUnwrap(s.next)
      sent.append(r.text)
      try s.receive(raw, for: r, at: start)
    }
    XCTAssertEqual(sent, ["03", "07", "0A", "020200"])
    XCTAssertNil(s.next)
    XCTAssertTrue(s.canReportEmpty)
    XCTAssertEqual(s.freezeStatus, "noFreeze")
    XCTAssertThrowsError(try s.receive("NO DATA", for: Request.frozen[1], at: start))
  }

  func testMalformedAndMissingNeverBecomeNegativeResults() throws {
    for reply in [
      "NO DATA", "7E8 04 43 02 04 01", "7E8 04 43 01 00 00", "7E9 02 43 00", "7E8 02 47 00",
      "7E8 06 43 02 04 01 04 01",
    ] {
      var s = DTCScan(at: start, demo: false)
      for raw in [reply, "7E8 02 47 00", "7E8 02 4A 00", "NO DATA"] {
        try s.receive(raw, for: XCTUnwrap(s.next), at: start)
      }
      XCTAssertEqual(s.status, "partial")
      XCTAssertFalse(s.canReportEmpty)
      XCTAssertEqual(s.responses["03"], reply == "NO DATA" ? .noDataPID : .invalidPID)
      XCTAssertNil(s.next)
    }
  }

  func testComparisonRequiresValidResponsesPerCategory() throws {
    let a = try scan(8)
    let b = try scan(70)
    let partial = try scan(90)
    let last = try scan(120)
    XCTAssertTrue(a.canReportEmpty)
    XCTAssertEqual(b.changes(from: a, category: "03")?.appeared, ["P0401"])
    XCTAssertNil(partial.changes(from: b, category: "03"))
    XCTAssertNil(last.changes(from: partial, category: "03"))
    XCTAssertNotNil(partial.changes(from: b, category: "07"))
    XCTAssertEqual(last.changes(from: b, category: "03")?.absent, ["P0401"])
    XCTAssertNil(a.changes(from: last, category: "03"))
    XCTAssertNil(a.changes(from: a, category: "03"))
    XCTAssertNil(b.changes(from: a, category: "020200"))
  }

  func testDistinctCategoriesAndRepeat() throws {
    var older = DTCScan(at: start, demo: false)
    var newer = DTCScan(at: start.addingTimeInterval(10), demo: false)
    for raw in ["7E8 04 43 01 04 01", "7E8 04 47 01 04 01", "7E8 02 4A 00", "NO DATA"] {
      try older.receive(raw, for: XCTUnwrap(older.next), at: start)
    }
    for raw in ["7E8 02 43 00", "7E8 04 47 01 04 01", "7E8 04 4A 01 04 01", "NO DATA"] {
      try newer.receive(raw, for: XCTUnwrap(newer.next), at: newer.started)
    }
    XCTAssertEqual(newer.changes(from: older, category: "03")?.absent, ["P0401"])
    XCTAssertEqual(newer.changes(from: older, category: "07")?.repeated, ["P0401"])
    XCTAssertEqual(newer.changes(from: older, category: "0A")?.appeared, ["P0401"])
    XCTAssertNil(try scan(70).changes(from: older, category: "03"))
    XCTAssertEqual(Set(newer.faults.map(\.id)).count, 2)
  }

  func testInterruptedScanIsUpdatedInPlace() throws {
    var s = DTCScan(at: start, demo: false)
    var t = Trip(start: start, demo: false)
    t.keep(s)
    XCTAssertNil(t.scans)
    try s.receive("7E8 04 43 01 04 01", for: XCTUnwrap(s.next), at: start)
    t.keep(s)
    try s.receive("7E8 02 47 00", for: XCTUnwrap(s.next), at: start)
    t.keep(s)
    t.keep(try scan(8))
    let copy = try JSONDecoder().decode(Trip.self, from: JSONEncoder().encode(t))
    XCTAssertEqual(copy.scans?.count, 1)
    XCTAssertEqual(copy.scans?.first?.status, "scanInterrupted")
    XCTAssertEqual(copy.scans?.first?.responses.count, 2)
    XCTAssertEqual(copy.faults.count, 1)
    XCTAssertEqual(copy.faults.first?.code, "P0401")
  }

  func testFreezeAndScanExport() throws {
    let b = try scan(70)
    XCTAssertEqual(b.freezeCode, "P0401")
    XCTAssertEqual(b.freezeStatus, "read")
    XCTAssertEqual(b.freeze[.rpm], 2000)
    XCTAssertEqual(b.freeze[.speed], 100)
    XCTAssertEqual(b.freeze[.coolant], 90)
    XCTAssertTrue(b.matches(" p04 "))
    XCTAssertFalse(b.matches("P0299"))
    let row = try XCTUnwrap(JSONSerialization.jsonObject(with: b.export()) as? [String: Any])
    XCTAssertEqual((row["units"] as? [String: String])?["speed"], "km/h")
    XCTAssertEqual((row["freezeValues"] as? [String: Double])?["rpm"], 2000)
    XCTAssertNil(row["vehicleReport"])
    XCTAssertNil(row["id"])
    var t = Trip(start: start, demo: true)
    t.keep(b)
    t.keep(try scan(90))
    XCTAssertEqual(t.scans?.first?.freeze[.rpm], 2000)
    XCTAssertNil(t.scans?.last?.freezeCode)
    XCTAssertTrue(t.freeze.isEmpty)
    XCTAssertEqual(t.faults.count, 1)
  }

  func testPartialFreezeIndependentFromFaultCoverage() throws {
    var s = DTCScan(at: start, demo: false)
    for reply in [
      "7E8 04 43 01 04 01", "7E8 02 47 00", "7E8 02 4A 00", "7E8 05 42 02 00 04 01", "NO DATA",
      "7E8 04 42 0D 00 00", "7E9 04 42 05 00 FF", "NO DATA",
    ] {
      try s.receive(reply, for: XCTUnwrap(s.next), at: start)
    }
    XCTAssertEqual(s.status, "read")
    XCTAssertEqual(s.freezeStatus, "partial")
    XCTAssertEqual(s.freeze, [.speed: 0])
    XCTAssertEqual(s.responses["020500"], .invalidPID)
    XCTAssertNil(s.next)
  }
}
