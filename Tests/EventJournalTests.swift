import XCTest

@testable import MonitorCore

final class EventJournalTests: XCTestCase {
  private let start = Date(timeIntervalSince1970: 1_735_689_600)
  private let p = Preferences()

  func testRepeatedAndCachedReadingsDoNotRestartAlarm() throws {
    var events = SessionEvents()
    let values: Values = [.coolant: 110, .speed: 30]
    XCTAssertTrue(p.alerts.isEmpty)
    XCTAssertEqual(
      events.observe(values, current: values, at: start, preferences: p).started, [.hotCoolant])
    XCTAssertFalse(
      events.observe([.speed: 30], current: values, at: start + 4, preferences: p).changed)
    XCTAssertEqual(events.episodes.first?.last, start)
    XCTAssertEqual(events.episodes.first?.samples, 1)
    XCTAssertTrue(
      events.observe([.coolant: 115], current: [.coolant: 115], at: start + 15, preferences: p)
        .started.isEmpty)
    XCTAssertTrue(
      events.observe(
        [.coolant: p.coolant], current: [.coolant: p.coolant], at: start + 18, preferences: p
      ).changed)
    let e = try XCTUnwrap(events.episodes.first)
    XCTAssertEqual(e.limit, p.coolant)
    XCTAssertEqual(e.samples, 2)
    XCTAssertEqual(e.extreme, 115)
    XCTAssertEqual(e.last, start + 15)
    XCTAssertEqual(e.normalAt, start + 18)
    XCTAssertEqual(e.normalValue, p.coolant)
    XCTAssertEqual(e.end, .backInRange)
    XCTAssertEqual(
      events.observe(values, current: values, at: start + 19, preferences: p).started, [.hotCoolant]
    )
    XCTAssertEqual(events.episodes.count, 2)
  }

  func testSimultaneousMetricsAndExtremes() {
    var events = SessionEvents()
    let readings: Values = [.volts: 11.2, .oil: 130, .coolant: 107]
    XCTAssertEqual(
      events.observe(readings, current: readings, at: start, preferences: p).started,
      [.hotCoolant, .hotOil, .lowBattery])
    let next: Values = [.volts: 11.0, .oil: 129, .coolant: 108]
    XCTAssertFalse(events.observe(next, current: next, at: start + 1, preferences: p).changed)
    XCTAssertEqual(events.episodes.map(\.extreme), [108, 130, 11.0])
    events.interrupt(.monitoringEnded)
    XCTAssertTrue(events.episodes.allSatisfy { $0.end == .monitoringEnded && $0.normalAt == nil })
  }

  func testMissingExpiredAndInvalidSamplesAreNotRecovery() {
    let v: Values = [.volts: 11]
    var events = SessionEvents()
    _ = events.observe(v, current: v, at: start, preferences: p)
    let normal: Values = [.volts: 12.4]
    _ = events.observe(normal, current: normal, at: start + 16, preferences: p)
    XCTAssertEqual(events.episodes.first?.end, .readingLost)
    XCTAssertNil(events.episodes.first?.normalAt)
    _ = events.observe(v, current: v, at: start + 17, preferences: p)
    XCTAssertTrue(events.expire(current: [:], at: start + 18, preferences: p))
    XCTAssertEqual(
      events.observe(v, current: v, at: start + 19, preferences: p).started, [.lowBattery])
    _ = events.observe([.volts: .nan], current: [.volts: .nan], at: start + 20, preferences: p)
    XCTAssertEqual(events.episodes.map(\.end), [.readingLost, .readingLost, .readingLost])
    XCTAssertTrue(
      events.observe(
        [.volts: -Double.infinity], current: [.volts: -Double.infinity], at: start + 21,
        preferences: p
      ).started.isEmpty)
  }

  func testEditedLimitAndGapNeverRewritePreviousEvents() throws {
    var events = SessionEvents()
    let v: Values = [.oil: 130]
    _ = events.observe(v, current: v, at: start, preferences: p)
    var new = p
    new.oil = 128
    XCTAssertTrue(events.expire(current: v, at: start + 1, preferences: new))
    XCTAssertTrue(events.observe([:], current: v, at: start + 2, preferences: new).started.isEmpty)
    XCTAssertEqual(
      events.observe(v, current: v, at: start + 3, preferences: new).started, [.hotOil])
    events.interrupt(.readingLost, at: start + 4)
    XCTAssertEqual(events.episodes.map(\.limit), [125, 128])
    XCTAssertEqual(events.episodes.map(\.end), [.changedLimit, .readingLost])
    XCTAssertEqual(events.gaps, [start + 4])
    let copy = try JSONDecoder().decode(SessionEvents.self, from: JSONEncoder().encode(events))
    XCTAssertEqual(copy.episodes.map(\.id), events.episodes.map(\.id))
    XCTAssertEqual(copy.gaps, events.gaps)
  }

  func testRetentionPreservesOngoingAlarms() {
    var events = SessionEvents()
    for i in 0...SessionEvents.capacity {
      let high: Values = [.oil: 131, .volts: 11]
      let good: Values = [.oil: 131, .volts: 13]
      _ = events.observe(high, current: high, at: start + Double(2 * i), preferences: p)
      _ = events.observe(good, current: good, at: start + Double(2 * i + 1), preferences: p)
    }
    XCTAssertEqual(events.episodes.count, SessionEvents.capacity)
    XCTAssertEqual(events.omitted, 2)
    XCTAssertNil(events.episodes.first?.end)
    XCTAssertEqual(events.episodes.first?.start, start)
    for i in 0...SessionEvents.capacity { events.interrupt(.readingLost, at: start + Double(i)) }
    XCTAssertEqual(events.gaps.count, SessionEvents.capacity)
    XCTAssertEqual(events.omitted, 3)
  }

  func testEventTimeFiltersAndModeIsolation() throws {
    var a = Trip(start: start - 10, demo: true)
    a.detect(true, at: start - 5, values: [:])
    a.faults = [Fault(category: "stored", code: "P0401", time: start)]
    _ = a.events?.observe([.oil: 135], current: [.oil: 135], at: start + 5, preferences: p)
    a.events?.interrupt(.readingLost, at: start + 10)
    a.last = start + 10
    var b = Trip(start: start, demo: false)
    b.faults = a.faults
    var c = Trip(start: start + 31 * 86400, demo: true)
    c.faults = [Fault(category: "stored", code: "P0401", time: c.start)]
    let history = [a, b, c]
    var calendar = Calendar(identifier: .iso8601)
    calendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
    let month = EventJournal(history, demo: true, period: .month, anchor: start, calendar: calendar)
    XCTAssertEqual(month.entries.map(\.time), [start + 10, start + 5, start])
    XCTAssertEqual(EventJournal(history, demo: false).entries.map(\.tripID), [b.id])
    XCTAssertEqual(EventJournal(history, demo: true, tripID: a.id).entries.count, 4)
    XCTAssertEqual(Set(EventJournal(history, demo: true).entries.map(\.id)).count, 5)
    for f in EventJournal.Filter.allCases where f != .all {
      XCTAssertEqual(EventJournal(history, demo: true, tripID: a.id, filter: f).entries.count, 1)
    }
  }

  func testLegacySummaryDoesNotInventAlarmOrGapDates() throws {
    var old = Trip(start: start, demo: false)
    old.peaks[.coolant] = 120
    old.gaps = 3
    old.faults = [Fault(category: "stored", code: "P0401", time: start)]
    var json = try XCTUnwrap(
      JSONSerialization.jsonObject(with: JSONEncoder().encode(old)) as? [String: Any])
    json.removeValue(forKey: "events")
    let decoded = try JSONDecoder().decode(
      Trip.self, from: JSONSerialization.data(withJSONObject: json))
    let log = EventJournal([decoded], demo: false)
    XCTAssertTrue(log.hasLegacy)
    XCTAssertEqual(log.entries.count, 1)
    XCTAssertNil(decoded.events)
  }

  func testDemoVoltageEpisodeInFullArchive() throws {
    var t = Trip(start: start, demo: true)
    for tick in 0...24 {
      let v = Demo(tick: tick).values
      _ = t.events?.observe(v, current: v, at: start + Double(tick), preferences: p)
    }
    let bytes = try Archive.export([Archive(trip: t, samples: [])], csv: false)
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .iso8601
    let restored = try XCTUnwrap(decoder.decode([Archive].self, from: bytes).first?.trip)
    let e = try XCTUnwrap(restored.events?.episodes.first)
    XCTAssertEqual(e.samples, 5)
    XCTAssertEqual(e.extreme, 11.4)
    XCTAssertEqual(e.normalAt, start + 17)
    XCTAssertEqual(e.normalValue, 14.2)
    XCTAssertEqual(e.end, .backInRange)
  }
}
