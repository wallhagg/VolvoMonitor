import Foundation

/// In-memory samples for one continuous connection. Charting never initiates a read.
struct LiveHistory {
  struct Point: Identifiable {
    let time: Date
    let value: Double
    let segment: Int
    var id: Date { time }
  }
  enum Window: Int, CaseIterable {
    case minute = 60
    case fiveMinutes = 300
  }

  private struct Series {
    var points = [Point]()
    var interrupted = false

    mutating func append(_ value: Double, at time: Date) {
      guard value.isFinite else {
        interrupted = true
        return
      }
      if let last = points.last, time <= last.time {
        if time == last.time { points.removeLast() } else { points.removeAll() }
      }
      let last = points.last
      let gap = interrupted || (last.map { time.timeIntervalSince($0.time) > 15 } ?? false)
      let segment = (last?.segment ?? 0) + (gap ? 1 : 0)
      interrupted = false
      points.append(Point(time: time, value: value, segment: segment))
      let cutoff = time.addingTimeInterval(-300)
      if let first = points.first, first.time < cutoff {
        points.removeFirst(points.prefix { $0.time < cutoff }.count)
      }
      // The channel is limited to four requests per second.
      if points.count > 1201 { points.removeFirst(points.count - 1201) }
    }
  }

  private var series = [Metric: Series]()
  private var previous = Set<Metric>()

  mutating func invalidateMissing(in values: Values) {
    for metric in previous where values[metric] == nil {
      series[metric]?.interrupted = true
    }
    previous = Set(values.keys)
  }

  mutating func record(input: Values, current: Values, at time: Date) {
    invalidateMissing(in: current)
    var updated = Set(input.keys)
    if input[.map] != nil || input[.barometer] != nil { updated.insert(.boost) }
    if input[.rate] != nil || input[.speed] != nil {
      updated.insert(.consumption)
      updated.insert(.average)
    }
    if input[.odometer] != nil { updated.insert(.since) }
    for metric in updated {
      guard let value = current[metric] else { continue }
      series[metric, default: Series()].append(value, at: time)
    }
  }

  func latest(_ metric: Metric) -> Date? {
    guard let data = series[metric], !data.interrupted else { return nil }
    return data.points.last?.time
  }

  func points(_ metric: Metric, window: Window, now: Date, imperial: Bool) -> [Point] {
    guard let data = series[metric] else { return [] }
    let lower = now.addingTimeInterval(-Double(window.rawValue))
    var breaks = 0
    return data.points.compactMap { point in
      guard point.time >= lower && point.time <= now else { return nil }
      guard let converted = metric.converted(point.value, imperial: imperial) else {
        breaks += 1
        return nil
      }
      return Point(time: point.time, value: converted.value, segment: point.segment + breaks)
    }
  }
}
