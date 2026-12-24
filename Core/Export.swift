import Foundation

struct Archive: Codable {
  let trip: Trip
  let samples: [Sample]
  static func export(_ records: [Archive], csv: Bool) throws -> Data {
    if !csv {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.sortedKeys]
      return try encoder.encode(records)
    }
    let iso = ISO8601DateFormatter()
    func n(_ x: Double?) -> String { x.map { String($0) } ?? "" }
    var rows = [
      "session,demo,start,end,result,mileage_km,distance_km,before_g,after_g,peak_C,mean_kmh,duration_s,source,confidence,metric,value,unit"
    ]
    for a in records {
      let t = a.trip
      let prefix = [t.id.uuidString, String(t.demo)]
      func row(_ fields: [String]) { rows.append((prefix + fields).joined(separator: ",")) }
      row([
        iso.string(from: t.start), iso.string(from: t.last), "trip", "", n(t.distance), "", "", "",
        n(t.meanSpeed), n(t.engine), "", "", "average", n(t.average), "l/100 km",
      ])
      for b in t.burns {
        row([
          iso.string(from: b.start), b.end.map { iso.string(from: $0) } ?? "", b.result.rawValue,
          n(b.mileage), n(b.distance), n(b.before), n(b.after), n(b.peak), n(b.mean), n(b.duration),
          b.source, b.confidence, "", "", "",
        ])
      }
      for f in t.faults {
        row(
          [iso.string(from: f.time), "", "DTC"] + Array(repeating: "", count: 7) + [
            f.category, "", "code", f.code, "",
          ])
      }
      for s in a.samples {
        let base =
          [iso.string(from: s.time), "", s.gap ? "gap" : "reading"] + Array(repeating: "", count: 9)
        if s.gap { row(base + ["", "", ""]) }
        for m in Metric.allCases where s.values[m] != nil {
          row(base + [m.rawValue, n(s.values[m]), m.unit])
        }
      }
    }
    return Data((rows.joined(separator: "\r\n") + "\r\n").utf8)
  }
}
