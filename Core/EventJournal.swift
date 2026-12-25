import Foundation

struct ThresholdEpisode: Codable, Identifiable {
  enum End: String, Codable {
    case backInRange, readingLost, changedLimit, monitoringEnded, recoveredSession
  }
  let id: UUID
  let metric: Metric
  let limit: Double
  let start: Date
  var last: Date
  var extreme: Double
  var samples = 1
  var end: End?
  var normalAt: Date?
  var normalValue: Double?

  init(metric: Metric, limit: Double, time: Date, value: Double) {
    id = UUID()
    self.metric = metric
    self.limit = limit
    start = time
    last = time
    extreme = value
  }
}

/// Track fresh sensor replies only. A timeout or a stopped session never proves recovery.
struct SessionEvents: Codable {
  static let capacity = 256
  private(set) var episodes: [ThresholdEpisode] = []
  private(set) var gaps: [Date] = []
  private(set) var omitted = 0

  mutating func interrupt(_ reason: ThresholdEpisode.End, at gap: Date? = nil) {
    for index in episodes.indices where episodes[index].end == nil {
      episodes[index].end = reason
    }
    if let gap {
      if gaps.count == Self.capacity {
        gaps.removeFirst()
        omitted += 1
      }
      gaps.append(gap)
    }
  }

  @discardableResult
  mutating func expire(current: Values, at time: Date, preferences: Preferences) -> Bool {
    var changed = false
    for i in episodes.indices where episodes[i].end == nil {
      let e = episodes[i]
      if preferences.threshold(e.metric) != e.limit {
        episodes[i].end = .changedLimit
      } else if current[e.metric]?.isFinite != true
        || !(0...15).contains(time.timeIntervalSince(e.last))
      {
        episodes[i].end = .readingLost
      } else {
        continue
      }
      changed = true
    }
    return changed
  }

  struct Update {
    var started: [Alert] = []
    var changed = false
  }

  mutating func observe(_ input: Values, current: Values, at time: Date, preferences p: Preferences)
    -> Update
  {
    var update = Update(changed: expire(current: current, at: time, preferences: p))
    for metric in Preferences.watchedMetrics {
      guard let x = input[metric], x.isFinite, current[metric] == x,
        let limit = p.threshold(metric), limit.isFinite
      else { continue }
      let alarm = p.alarm(metric, x)
      if let i = episodes.lastIndex(where: { $0.metric == metric && $0.end == nil }) {
        if alarm {
          episodes[i].last = time
          let previous = episodes[i].extreme
          episodes[i].extreme = metric == .volts ? min(previous, x) : max(previous, x)
          episodes[i].samples += 1
        } else {
          episodes[i].end = .backInRange
          episodes[i].normalAt = time
          episodes[i].normalValue = x
          update.changed = true
        }
      } else if alarm {
        let alert: Alert
        switch metric {
        case .volts: alert = .lowBattery
        case .coolant: alert = .hotCoolant
        case .oil: alert = .hotOil
        default: continue
        }
        // Keep ongoing events even if a different sensor oscillates around its limit.
        if episodes.count >= Self.capacity, let old = episodes.firstIndex(where: { $0.end != nil })
        {
          episodes.remove(at: old)
          omitted += 1
        }
        episodes.append(ThresholdEpisode(metric: metric, limit: limit, time: time, value: x))
        update.started.append(alert)
        update.changed = true
      }
    }
    return update
  }
}

struct EventJournal {
  enum Filter: String, CaseIterable {
    case all, thresholdEvents, dpfEvents, dtcEvents, gapEvents
  }
  enum Detail {
    case threshold(ThresholdEpisode)
    case cycle(Burn)
    case fault(Fault)
    case gap
  }
  struct Entry: Identifiable {
    let id: String
    let time: Date
    let tripID: UUID
    let detail: Detail
  }
  let entries: [Entry]
  let hasLegacy: Bool
  let omitted: Int

  init(
    _ trips: [Trip], demo: Bool, tripID: UUID? = nil, filter: Filter = .all,
    period: CycleAnalysis.Period = .all, anchor: Date = Date(), calendar: Calendar = .current
  ) {
    let range = period.component.flatMap { calendar.dateInterval(of: $0, for: anchor) }
    var rows = [Entry]()
    var legacy = false
    var dropped = 0
    for trip in trips where trip.demo == demo && (tripID == nil || trip.id == tripID) {
      if let range, trip.start >= range.end { continue }
      if range.map({ trip.last >= $0.start }) ?? true {
        if trip.events == nil { legacy = true }
        dropped += trip.events?.omitted ?? 0
      }
      func add(_ date: Date, _ category: Filter, _ key: String, _ detail: Detail) {
        guard filter == .all || filter == category else { return }
        if let range, !(range.start..<range.end).contains(date) { return }
        rows.append(
          Entry(
            id: trip.id.uuidString + category.rawValue + key, time: date, tripID: trip.id,
            detail: detail))
      }
      if let events = trip.events {
        for e in events.episodes { add(e.start, .thresholdEvents, e.id.uuidString, .threshold(e)) }
        for (i, date) in events.gaps.enumerated() { add(date, .gapEvents, String(i), .gap) }
      }
      for b in trip.burns { add(b.start, .dpfEvents, b.id.uuidString, .cycle(b)) }
      for f in trip.faults { add(f.time, .dtcEvents, f.id, .fault(f)) }
    }
    entries = rows.sorted { $0.time == $1.time ? $0.id < $1.id : $0.time > $1.time }
    hasLegacy = legacy
    omitted = dropped
  }
}
