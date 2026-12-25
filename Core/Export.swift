import Foundation

struct Archive: Codable {
  let trip: Trip
  let samples: [Sample]
  private struct BurnMetrics: Codable {
    let id: UUID
    let confidence: String
    let durationSeconds: Double?
    let meanSpeedKmh: Double?
  }
  private let burnMetrics: [BurnMetrics]?
  init(trip: Trip, samples: [Sample]) {
    self.trip = trip
    self.samples = samples
    burnMetrics = trip.burns.map {
      BurnMetrics(
        id: $0.id, confidence: $0.confidence, durationSeconds: $0.duration, meanSpeedKmh: $0.mean)
    }
  }
  static func export(_ records: [Archive], csv: Bool) throws -> Data {
    var data = Data()
    try stream(records, csv: csv, fetch: { $0 }) { data.append($0) }
    return data
  }

  /// Materialize only one trip at a time and bound CSV buffering.
  static func stream<S: Sequence>(
    _ items: S, csv: Bool,
    fetch: (S.Element) throws -> Archive, write: (Data) throws -> Void
  ) throws {
    if !csv {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.sortedKeys]
      try write(Data("[".utf8))
      var first = true
      for item in items {
        try Task.checkCancellation()
        if !first { try write(Data(",".utf8)) }
        try write(encoder.encode(fetch(item)))
        first = false
      }
      try write(Data("]".utf8))
      return
    }
    let iso = ISO8601DateFormatter()
    func n(_ x: Double?) -> String { x.map { String($0) } ?? "" }
    var buffer = Data(
      "session,demo,start,end,result,mileage_km,distance_km,before_g,after_g,peak_C,mean_kmh,duration_s,source,confidence,metric,value,unit\r\n"
        .utf8)
    for item in items {
      try Task.checkCancellation()
      let a = try fetch(item)
      let t = a.trip
      let prefix = [t.id.uuidString, String(t.demo)]
      func row(_ fields: [String]) throws {
        buffer.append(contentsOf: (prefix + fields).joined(separator: ",").utf8)
        buffer.append(contentsOf: [13, 10])
        if buffer.count >= 256 * 1024 {
          try Task.checkCancellation()
          try write(buffer)
          buffer.removeAll(keepingCapacity: true)
        }
      }
      try row([
        iso.string(from: t.start), iso.string(from: t.last), "trip", "", n(t.measuredDistance), "",
        "", "",
        n(t.meanSpeed), n(t.engine), "", "", "average", n(t.average), "l/100 km",
      ])
      for b in t.burns {
        try row([
          iso.string(from: b.start), b.end.map { iso.string(from: $0) } ?? "", b.result.rawValue,
          n(b.mileage), n(b.distance), n(b.before), n(b.after), n(b.peak), n(b.mean), n(b.duration),
          b.source, b.confidence, "", "", "",
        ])
      }
      for f in t.faults {
        try row(
          [iso.string(from: f.time), "", "DTC"] + Array(repeating: "", count: 7) + [
            f.category, "", "code", f.code, "",
          ])
      }
      if let code = t.freezeCode {
        for m in Metric.allCases where t.freeze[m] != nil {
          try row(
            ["", "", "freeze"] + Array(repeating: "", count: 7) + [
              code, "", m.rawValue, n(t.freeze[m]), m.unit,
            ])
        }
      }
      for s in a.samples {
        let base =
          [iso.string(from: s.time), "", s.gap ? "gap" : "reading"] + Array(repeating: "", count: 9)
        if s.gap { try row(base + ["", "", ""]) }
        for m in Metric.allCases where s.values[m] != nil {
          try row(base + [m.rawValue, n(s.values[m]), m.unit])
        }
      }
    }
    if !buffer.isEmpty { try write(buffer) }
  }
}
