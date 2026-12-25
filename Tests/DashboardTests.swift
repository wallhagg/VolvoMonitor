import XCTest

@testable import MonitorCore

final class DashboardTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_700_000_000)

  func testRestores14PreferencesAndCustomOrder() throws {
    let old = Data(
      #"""
      {"mode":"wifi","language":"en","imperial":true,"order":["oil","speed","differential"],
       "widget":["coolant","speed"],"periods":["oil",2],"alerts":["lowBattery"],"speak":false,
       "coolant":102,"oil":126,"volts":11.9,"days":7,"host":"192.168.10.2","port":35001,
       "name":"Test","profile":2,"live":false}
      """#.utf8)
    let p = try JSONDecoder().decode(Preferences.self, from: old)
    XCTAssertEqual(p.selectedPage, .drivingPage)
    XCTAssertEqual(p.displayedTiles, [.oil, .speed, .differential])
    XCTAssertEqual(p.widget, [.coolant, .speed])
    XCTAssertEqual(p.periods[.oil], 2)
    XCTAssertEqual(p.alerts, [.lowBattery])
    XCTAssertEqual(p.port, 35001)
    XCTAssertEqual(p.coolant, 102)
    XCTAssertTrue(p.imperial)
  }

  func testIndependentPagesAndSinglePageReset() throws {
    var p = Preferences()
    let widget = p.widget
    p.tiles = [.speed, .rpm]
    p.selectedPage = .filterPage
    p.tiles = [.differential, .differential, .inlet, .outlet, .oil]
    p.largeTiles = true
    XCTAssertEqual(p.displayedTiles, [.differential, .inlet, .outlet])
    p = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
    XCTAssertEqual(p.selectedPage, .filterPage)
    XCTAssertEqual(p.tiles, [.differential, .inlet, .outlet, .oil])
    XCTAssertEqual(p.displayedTiles.count, 3)
    p.resetPage()
    XCTAssertEqual(p.tiles, DashboardPage.filterPage.defaults)
    p.selectedPage = .drivingPage
    XCTAssertEqual(p.tiles, [.speed, .rpm])
    XCTAssertEqual(p.widget, widget)
    p.selectedPage = .enginePage
    p.tiles = []
    XCTAssertTrue(p.displayedTiles.isEmpty)
    p.selectedPage = .fuelPage
    XCTAssertEqual(p.tiles, DashboardPage.fuelPage.defaults)
  }

  func testDefaultLayoutsUseExistingMetricsAndAlertBoundaries() {
    var p = Preferences()
    for page in DashboardPage.allCases {
      p.selectedPage = page
      XCTAssertFalse(p.tiles.isEmpty)
      XCTAssertEqual(Set(p.tiles).count, p.tiles.count)
      for m in p.tiles {
        XCTAssertTrue(m.calculated || OBD.metrics.values.contains { $0.contains(m) })
      }
    }
    p.imperial = true
    XCTAssertFalse(p.alarm(.oil, p.oil))
    XCTAssertTrue(p.alarm(.oil, p.oil + 1))
    XCTAssertFalse(p.alarm(.volts, p.volts))
    XCTAssertTrue(p.alarm(.volts, p.volts - 0.1))
    XCTAssertFalse(p.alarm(.coolant, nil))
    XCTAssertFalse(p.alarm(.coolant, .infinity))
    XCTAssertNil(p.threshold(.speed))
    XCTAssertEqual(Metric.coolant.display(p.threshold(.coolant), imperial: true), "221.0 °F")
  }

  func testOnlyNewSamplesAndDependentCalculationsAdvance() {
    var h = LiveHistory()
    let current: Values = [
      .speed: 80, .rpm: 1600, .consumption: 5, .average: 5.2, .boost: 0.2, .since: 100,
    ]
    h.record(input: [.speed: 80, .map: 120, .odometer: 5100], current: current, at: start)
    h.record(input: [.rpm: 1600], current: current, at: start.addingTimeInterval(4))
    for m in [Metric.speed, .consumption, .average, .boost, .since] {
      XCTAssertEqual(h.latest(m), start)
    }
    XCTAssertEqual(h.latest(.rpm), start.addingTimeInterval(4))
    XCTAssertEqual(
      h.points(.speed, window: .minute, now: start.addingTimeInterval(5), imperial: false).count, 1)
  }

  func testExplicitDropoutAndTimeoutBreakLines() {
    var h = LiveHistory()
    let v: Values = [.differential: 0]
    h.record(input: v, current: v, at: start)
    h.invalidateMissing(in: [:])
    XCTAssertNil(h.latest(.differential))
    for offset in [2.0, 17, 33] {
      h.record(input: v, current: v, at: start.addingTimeInterval(offset))
    }
    let points = h.points(
      .differential, window: .minute, now: start.addingTimeInterval(33), imperial: false)
    XCTAssertEqual(points.map(\.segment), [0, 1, 1, 2])
    XCTAssertEqual(points.map(\.value), [0, 0, 0, 0])
  }

  func testWindowBoundariesAndMemoryCap() {
    var h = LiveHistory()
    for i in 0...2000 {
      let v: Values = [.rpm: Double(i)]
      h.record(input: v, current: v, at: start.addingTimeInterval(Double(i) / 10))
    }
    let end = start.addingTimeInterval(200)
    XCTAssertEqual(h.points(.rpm, window: .fiveMinutes, now: end, imperial: false).count, 1201)
    XCTAssertEqual(h.points(.rpm, window: .minute, now: end, imperial: false).count, 601)
    XCTAssertTrue(
      h.points(.rpm, window: .fiveMinutes, now: end.addingTimeInterval(301), imperial: false)
        .isEmpty)
    XCTAssertTrue(h.points(.rpm, window: .minute, now: start, imperial: false).isEmpty)
  }

  func testDisplayUnitsAndUnrepresentableConsumption() {
    var h = LiveHistory()
    for (i, n) in [5.0, 0, 10].enumerated() {
      let v: Values = [.consumption: n, .inlet: 0]
      h.record(input: v, current: v, at: start.addingTimeInterval(Double(i)))
    }
    let end = start.addingTimeInterval(2)
    let converted = h.points(.consumption, window: .minute, now: end, imperial: true)
    XCTAssertEqual(converted.map(\.segment), [0, 1])
    XCTAssertEqual(converted.map(\.value).max()!, 235.215 / 5, accuracy: 0.0001)
    XCTAssertEqual(h.points(.inlet, window: .minute, now: end, imperial: true).last?.value, 32)
    XCTAssertEqual(h.points(.consumption, window: .minute, now: end, imperial: false).count, 3)
  }

  func testRepeatedAndBackwardClockCannotDuplicateOrMixSamples() {
    var h = LiveHistory()
    for (time, value) in [(1.0, 800.0), (1, 900), (2, 1000)] {
      h.record(input: [.rpm: value], current: [.rpm: value], at: start.addingTimeInterval(time))
    }
    let end = start.addingTimeInterval(2)
    XCTAssertEqual(
      h.points(.rpm, window: .minute, now: end, imperial: false).map(\.value), [900, 1000])
    h.record(input: [.rpm: 700], current: [.rpm: 700], at: start)
    XCTAssertEqual(h.points(.rpm, window: .minute, now: end, imperial: false).map(\.value), [700])
  }
}
