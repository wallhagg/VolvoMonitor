import Foundation

/// Additional integration times are known only for sessions recorded from version 1.6.
struct FuelObservation: Codable {
  private(set) var pairedSeconds = 0.0
  private(set) var runningSpeedSeconds = 0.0
  private(set) var stationarySeconds = 0.0
  private(set) var stationaryFuelSeconds = 0.0
  private(set) var stationaryLiters = 0.0

  mutating func record(_ seconds: Double, values: Values) {
    guard seconds > 0, seconds <= 15, let speed = values[.speed] else { return }
    if values[.rate] != nil { pairedSeconds += seconds }
    guard let rpm = values[.rpm], rpm > 0 else { return }
    runningSpeedSeconds += seconds
    guard speed == 0 else { return }
    stationarySeconds += seconds
    if let rate = values[.rate] {
      stationaryFuelSeconds += seconds
      stationaryLiters += rate * seconds / 3600
    }
  }
}

extension Trip {
  // A positive legacy integral proves data existed. Two legacy zeros alone do not.
  var fuelMeasured: Bool {
    (fuelObservation?.pairedSeconds ?? 0) > 0 || covered > 0 || liters > 0
  }
}

struct TripTotals: Encodable {
  let sessions, sessionsWithFuel, sessionsWithSpeed, sessionsWithIdleData: Int
  let gaps, finishedCycles, interruptedCycles, sessionsWithCodes: Int
  let distanceKm, fuelDistanceKm, fuelLiters, litersPer100Km, fuelDistancePercent: Double?
  let engineSeconds: Double
  let drivingSeconds, averageKmh, stationarySeconds, stationaryLiters,
    stationaryFuelSeconds: Double?

  init(_ trips: [Trip]) {
    sessions = trips.count
    sessionsWithCodes = trips.filter { !$0.faults.isEmpty }.count
    gaps = trips.reduce(0) { $0 + $1.gaps }
    finishedCycles = trips.reduce(0) { $0 + $1.burns.filter { $0.result == .finished }.count }
    interruptedCycles = trips.reduce(0) { $0 + $1.burns.filter { $0.result == .interrupted }.count }
    engineSeconds = trips.reduce(0) { $0 + $1.engine }
    let speed = trips.filter { $0.speedSeconds > 0 }
    sessionsWithSpeed = speed.count
    let seconds = speed.reduce(0) { $0 + $1.speedSeconds }
    let distance = speed.reduce(0) { $0 + $1.distance }
    distanceKm = speed.isEmpty ? nil : distance
    drivingSeconds = speed.isEmpty ? nil : speed.reduce(0) { $0 + $1.driving }
    averageKmh = seconds > 0 ? 3600 * distance / seconds : nil

    let fuel = trips.filter(\.fuelMeasured)
    sessionsWithFuel = fuel.count
    let covered = fuel.reduce(0) { $0 + $1.covered }
    let liters = fuel.reduce(0) { $0 + $1.liters }
    fuelDistanceKm = fuel.isEmpty ? nil : covered
    fuelLiters = fuel.isEmpty ? nil : liters
    fuelDistancePercent = distance > 0 ? min(100, 100 * covered / distance) : nil
    litersPer100Km = covered > 0.01 ? 100 * liters / covered : nil

    let idle = trips.compactMap(\.fuelObservation).filter { $0.runningSpeedSeconds > 0 }
    sessionsWithIdleData = idle.count
    stationarySeconds = idle.isEmpty ? nil : idle.reduce(0) { $0 + $1.stationarySeconds }
    let tracked = idle.reduce(0) { $0 + $1.stationaryFuelSeconds }
    stationaryFuelSeconds = idle.isEmpty ? nil : tracked
    stationaryLiters = tracked > 0 ? idle.reduce(0) { $0 + $1.stationaryLiters } : nil
  }

  /// A local estimate for the measured volume. The entered price never goes into an export.
  func cost(pricePerLiter input: String) -> Double? {
    guard let fuelLiters else { return nil }
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(
      of: ",", with: ".")
    let parts = text.split(separator: ".", omittingEmptySubsequences: false)
    guard (1...2).contains(parts.count),
      parts.allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy { (48...57).contains($0) } }),
      let price = Double(text), price.isFinite, price > 0
    else { return nil }
    let result = fuelLiters * price
    return result.isFinite ? result : nil
  }
}

struct TripAnalysis {
  enum Filter: String, CaseIterable {
    case all, withFuel, withoutFuel, withDPF, withDTC, withGaps
    func includes(_ trip: Trip) -> Bool {
      switch self {
      case .all: return true
      case .withFuel: return trip.fuelMeasured
      case .withoutFuel: return !trip.fuelMeasured
      case .withDPF: return !trip.burns.isEmpty
      case .withDTC: return !trip.faults.isEmpty
      case .withGaps: return trip.gaps > 0
      }
    }
  }
  struct Bucket: Identifiable {
    let start: Date
    let totals: TripTotals
    var id: Date { start }
  }
  let demo: Bool
  let range: DateInterval?
  let grouping: Calendar.Component
  let trips: [Trip]
  let totals: TripTotals
  let buckets: [Bucket]

  init(
    _ history: [Trip], demo: Bool, period: CycleAnalysis.Period, anchor: Date,
    filter: Filter, calendar: Calendar = .current
  ) {
    self.demo = demo
    let interval = period.component.flatMap { calendar.dateInterval(of: $0, for: anchor) }
    range = interval
    let selected = history.filter { trip in
      guard trip.closed, trip.demo == demo, filter.includes(trip) else { return false }
      guard let interval else { return true }
      return interval.start <= trip.start && trip.start < interval.end
    }.sorted { $0.start > $1.start }
    trips = selected
    totals = TripTotals(selected)
    let component: Calendar.Component = period == .all ? .year : period == .year ? .month : .day
    grouping = component
    let groups = Dictionary(grouping: selected) { trip in
      calendar.dateInterval(of: component, for: trip.start)?.start ?? trip.start
    }
    buckets = groups.map { Bucket(start: $0.key, totals: TripTotals($0.value)) }.sorted {
      $0.start < $1.start
    }
  }

  static func volume(_ liters: Double?, imperial: Bool) -> String {
    guard let liters, liters.isFinite else { return "—" }
    return imperial
      ? String(format: "%.3f US gal", liters / 3.78541) : String(format: "%.3f l", liters)
  }
}

/// One row per selected closed trip, with metric units and no raw data or vehicle identifiers.
struct TripReport: Encodable {
  struct Row: Encodable {
    let start, end: Date
    let totals: TripTotals
  }
  let demo: Bool
  let totals: TripTotals
  let rows: [Row]
  init(_ analysis: TripAnalysis) {
    demo = analysis.demo
    totals = analysis.totals
    rows = analysis.trips.map { Row(start: $0.start, end: $0.last, totals: TripTotals([$0])) }
  }
  func export(csv: Bool) throws -> Data {
    if !csv {
      let encoder = JSONEncoder()
      encoder.dateEncodingStrategy = .iso8601
      encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
      return try encoder.encode(self)
    }
    var data = Data(
      "demo,start,end,engine_s,driving_s,distance_km,average_kmh,fuel_distance_km,fuel_distance_pct,fuel_l,l_per_100km,stationary_s,stationary_fuel_s,stationary_l,gaps,finished_dpf,interrupted_dpf,has_dtc\r\n"
        .utf8)
    let iso = ISO8601DateFormatter()
    for row in rows {
      let t = row.totals
      let numbers: [Double?] = [
        t.engineSeconds, t.drivingSeconds, t.distanceKm, t.averageKmh, t.fuelDistanceKm,
        t.fuelDistancePercent, t.fuelLiters, t.litersPer100Km, t.stationarySeconds,
        t.stationaryFuelSeconds, t.stationaryLiters,
      ]
      var fields = [String(demo), iso.string(from: row.start), iso.string(from: row.end)]
      fields += numbers.map { $0.map { String($0) } ?? "" }
      fields += [
        String(t.gaps), String(t.finishedCycles), String(t.interruptedCycles),
        String(t.sessionsWithCodes > 0),
      ]
      data.append(contentsOf: (fields.joined(separator: ",") + "\r\n").utf8)
    }
    return data
  }
}
