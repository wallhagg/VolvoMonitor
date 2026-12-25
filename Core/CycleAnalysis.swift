import Foundation

struct Cycle: Identifiable {
  let tripID: UUID
  let burn: Burn
  var id: UUID { burn.id }
  var complete: Bool { burn.observedStart == true && burn.result == .finished }
}

struct CycleAnalysis {
  enum Period: String, CaseIterable {
    case all, week, month, year
    var component: Calendar.Component? {
      switch self {
      case .all: return nil
      case .week: return .weekOfYear
      case .month: return .month
      case .year: return .year
      }
    }
  }
  let cycles: [Cycle]
  let range: DateInterval?
  init(trips: [Trip], period: Period = .all, anchor: Date = Date(), calendar: Calendar = .current) {
    let interval = period.component.flatMap { calendar.dateInterval(of: $0, for: anchor) }
    range = interval
    cycles = trips.flatMap { trip in
      trip.burns.compactMap { burn -> Cycle? in
        if let interval, !(interval.start..<interval.end).contains(burn.start) { return nil }
        return Cycle(tripID: trip.id, burn: burn)
      }
    }.sorted { $0.burn.start > $1.burn.start }
  }

  func filtered(_ result: Regen?) -> [Cycle] {
    cycles.filter { result == nil || $0.burn.result == result }
  }
  var durations: [Double] {
    cycles.filter(\.complete).compactMap(\.burn.duration).filter { $0 >= 0 }
  }
  var intervals: [Double] {
    // Never bridge an intervening incomplete or uncertain observation.
    zip(cycles, cycles.dropFirst()).compactMap { newer, older in
      guard newer.complete, older.complete, let a = newer.burn.mileage,
        let b = older.burn.mileage, a >= b
      else { return nil }
      return a - b
    }
  }
  static func mean(_ values: [Double]) -> Double? {
    values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
  }
}

// Only closed, selected DPF events. Excludes identifiers, calibration, codes and raw samples.
enum CycleExport {
  private struct Row: Encodable {
    let demo: Bool
    let start, end: Date
    let result, source, confidence: String
    let observedStart: Bool?
    let kind: String?
    let seconds, startKm, endKm, distanceKm, meanKmh: Double?
    let peakDPFCelsius, peakDifferentialMbar, sootBeforeG, sootAfterG: Double?
    init?(_ cycle: Cycle) {
      let b = cycle.burn
      guard let stop = b.end, stop >= b.start, b.result != .active else { return nil }
      demo = b.source == "demo"
      start = b.start
      end = stop
      result = b.result.rawValue
      source = demo ? "demo" : b.source == "018B" ? "PID 018B" : "unknown"
      confidence = b.confidence
      observedStart = b.observedStart
      kind = b.kind?.rawValue
      seconds = b.duration
      startKm = b.mileage
      endKm = b.endMileage
      distanceKm = b.distance
      meanKmh = b.mean
      peakDPFCelsius = b.peak
      peakDifferentialMbar = b.peakPressure
      sootBeforeG = b.before
      sootAfterG = b.after
    }
    func csv(_ iso: ISO8601DateFormatter) -> String {
      var columns = [
        String(demo), iso.string(from: start), iso.string(from: end), result, source, confidence,
        observedStart.map { String($0) } ?? "", kind ?? "",
      ]
      let numbers = [
        seconds, startKm, endKm, distanceKm, meanKmh, peakDPFCelsius, peakDifferentialMbar,
        sootBeforeG, sootAfterG,
      ]
      columns += numbers.map { $0.map { String($0) } ?? "" }
      return columns.joined(separator: ",") + "\r\n"
    }
  }
  static func data(_ cycles: [Cycle], csv: Bool) throws -> Data {
    let rows = cycles.compactMap(Row.init)
    if csv {
      var result = Data(
        "demo,start,end,result,source,confidence,observed_start,kind,seconds,start_km,end_km,distance_km,mean_kmh,peak_dpf_c,peak_differential_mbar,soot_before_g,soot_after_g\r\n"
          .utf8)
      let iso = ISO8601DateFormatter()
      for row in rows { result.append(contentsOf: row.csv(iso).utf8) }
      return result
    }
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    return try encoder.encode(rows)
  }
}

struct TracePoint: Identifiable {
  let id: Int
  let seconds, raw, value: Double
  let segment: Int
}

enum Trace {
  static func points(_ samples: [Sample], metric: Metric, start: Date, end: Date, imperial: Bool)
    -> [TracePoint]
  {
    var segment = 0
    var previous: Date?
    var result = [TracePoint]()
    for sample in samples where sample.time >= start && sample.time <= end {
      guard !sample.gap, let raw = sample.values[metric],
        let reading = metric.converted(raw, imperial: imperial)
      else {
        segment += 1
        previous = nil
        continue
      }
      if let previous, !(0...15).contains(sample.time.timeIntervalSince(previous)) { segment += 1 }
      result.append(
        TracePoint(
          id: result.count, seconds: sample.time.timeIntervalSince(start),
          raw: raw, value: reading.value, segment: segment))
      previous = sample.time
    }
    return result
  }
}
