import Foundation

enum Metric: String, Codable, CaseIterable, Identifiable {
  case rpm, speed, coolant, oil, intake, ambient, load, map, boost, boostTarget, barometer
  case rail, railTarget, maf, pedal, egr, egrTarget, volts, rate, consumption, average, runtime,
    odometer
  case boostActual, boostDeviation, egt1, egt2, egt3, egt4, intervalMinutes
  case differential, inlet, outlet, soot, grams, ash, since, trigger, interval
  var id: String { rawValue }
  var calculated: Bool { [.boost, .boostDeviation, .consumption, .average, .since].contains(self) }
  var unit: String {
    switch self {
    case .rpm: return "rpm"
    case .speed: return "km/h"
    case .coolant, .oil, .intake, .ambient, .inlet, .outlet, .egt1, .egt2, .egt3, .egt4: return "°C"
    case .boost, .boostTarget, .boostActual, .boostDeviation, .rail, .railTarget: return "bar"
    case .map, .barometer: return "kPa"
    case .maf: return "g/s"
    case .volts: return "V"
    case .rate: return "l/h"
    case .consumption, .average: return "l/100 km"
    case .intervalMinutes: return "min"
    case .runtime: return "s"
    case .odometer, .since, .interval: return "km"
    case .grams, .ash: return "g"
    case .differential: return "mbar"
    default: return "%"
    }
  }
  func converted(_ value: Double, imperial: Bool) -> (value: Double, unit: String)? {
    guard value.isFinite else { return nil }
    var v = value
    var u = unit
    if imperial {
      switch unit {
      case "°C":
        v = v * 1.8 + 32
        u = "°F"
      case "km", "km/h":
        v /= 1.609344
        u = unit == "km" ? "mi" : "mph"
      case "bar", "mbar", "kPa":
        v *= unit == "bar" ? 14.5038 : unit == "kPa" ? 0.145038 : 0.0145038
        u = "psi"
      case "l/100 km":
        guard v > 0 else { return nil }
        v = 235.215 / v
        u = "mpg US"
      case "l/h":
        v /= 3.78541
        u = "gal/h"
      default: break
      }
    }
    return v.isFinite ? (v, u) : nil
  }
  func display(_ value: Double?, imperial: Bool) -> String {
    guard let value, let (v, u) = converted(value, imperial: imperial) else { return "—" }
    return formatted(v, unit: u)
  }
  func formatted(_ v: Double, unit u: String) -> String {
    let digits =
      [.rpm, .runtime, .speed].contains(self)
      ? 0
      : ([Metric.boost, .boostTarget, .boostActual, .boostDeviation].contains(self) || u == "psi"
        ? 2 : 1)
    return String(format: "%.*f %@", digits, v, u)
  }
}
typealias Values = [Metric: Double]
enum Regen: String, Codable { case unknown, inactive, active, finished, interrupted }
enum Mode: String, Codable { case demo, ble, wifi }
struct Reading: Codable {
  let value: Double
  let time: Date
  func current(_ now: Date, ttl: Double = 15) -> Double? {
    (0...ttl).contains(now.timeIntervalSince(time)) ? value : nil
  }
}
struct Fault: Identifiable, Codable {
  var id: String { category + code }
  let category: String
  let code: String
  let time: Date
}
struct Sample: Codable {
  var time: Date
  var values: Values
  var gap = false
}
