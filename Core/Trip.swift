import Foundation

struct Burn: Codable, Identifiable {
  var id = UUID()
  let start: Date
  let mileage: Double?
  let before: Double?
  let source: String
  var confidence: String { source == "demo" ? "demo" : "directFlag" }
  // nil means the older archive did not record the transition.
  var observedStart: Bool?
  enum Kind: String, Codable { case regenActive, regenPassive, regenMixed }
  var kind: Kind?
  var peakPressure: Double?
  var end: Date?
  var endMileage: Double?
  func distanceSince(at current: Double?) -> Double? {
    guard result == .finished, let current, let endMileage, current >= endMileage else {
      return nil
    }
    return current - endMileage
  }
  var result = Regen.active
  var after: Double?
  var peak: Double?
  var distance: Double?
  var speedSeconds = 0.0
  var mean: Double? { speedSeconds > 0 ? distance.map { $0 * 3600 / speedSeconds } : nil }
  var duration: Double? { end?.timeIntervalSince(start) }
}
struct Trip: Codable, Identifiable {
  var id = UUID()
  let start: Date
  let demo: Bool
  var last: Date
  var closed = false
  var engine = 0.0, driving = 0.0, distance = 0.0, liters = 0.0, covered = 0.0
  var speedSeconds = 0.0
  private(set) var fuelObservation: FuelObservation?
  var peaks = Values(), totals = Values(), weights = Values()
  var burns = [Burn]()
  private var lastInactive: Date?
  var faults = [Fault]()
  var scans: [DTCScan]?
  var freeze = Values(), freezeCode: String?
  var vehicleReport: VehicleReport?
  var events: SessionEvents?
  var gaps = 0
  var measuredDistance: Double? { speedSeconds > 0 ? distance : nil }
  var meanSpeed: Double? { speedSeconds > 0 ? distance * 3600 / speedSeconds : nil }
  var average: Double? { covered > 0.01 ? liters * 100 / covered : nil }
  func mean(_ m: Metric) -> Double? {
    guard let w = weights[m], w > 0 else { return nil }
    return totals[m].map { $0 / w }
  }
  init(start: Date, demo: Bool) {
    self.start = start
    last = start
    self.demo = demo
    fuelObservation = FuelObservation()
    events = SessionEvents()
  }
  var active: Burn? { burns.last?.result == .active ? burns.last : nil }

  mutating func record(_ time: Date, _ v: Values) {
    let dt = time.timeIntervalSince(last)
    guard dt >= 0 else { return }
    last = time
    guard dt <= 15 else {
      events?.interrupt(.readingLost, at: time)
      gaps += 1
      return
    }
    if (v[.rpm] ?? 0) > 0 { engine += dt }
    fuelObservation?.record(dt, values: v)
    if let speed = v[.speed] {
      speedSeconds += dt
      if speed > 0 { driving += dt }
      let km = speed * dt / 3600
      distance += km
      if let rate = v[.rate] {
        covered += km
        liters += rate * dt / 3600
      }
      if var burn = active {
        burn.distance = (burn.distance ?? 0) + km
        burn.speedSeconds += dt
        burns[burns.count - 1] = burn
      }
    }
    for m in [
      Metric.coolant, .oil, .speed, .inlet, .outlet, .ambient, .intake, .egt1, .egt2, .egt3, .egt4,
    ] {
      if let x = v[m] {
        peaks[m] = max(peaks[m] ?? x, x)
        totals[m, default: 0] += x * dt
        weights[m, default: 0] += dt
      }
    }
    if var burn = active {
      if let temp = [v[.inlet], v[.outlet]].compactMap({ $0 }).max() {
        burn.peak = max(burn.peak ?? temp, temp)
      }
      if let pressure = v[.differential] {
        burn.peakPressure = max(burn.peakPressure ?? pressure, pressure)
      }
      burns[burns.count - 1] = burn
    }
  }
  @discardableResult
  mutating func detect(
    _ flag: Bool?, at time: Date, values: Values, engineOff: Bool = false, activeType: Bool? = nil
  )
    -> Regen
  {
    defer { lastInactive = !engineOff && flag == false ? time : nil }
    if active != nil && (engineOff || flag != true) {
      let i = burns.count - 1
      burns[i].end = time
      burns[i].endMileage = values[.odometer]
      burns[i].after = values[.grams]
      burns[i].result = engineOff ? .interrupted : flag == false ? .finished : .unknown
      return burns[i].result
    }
    guard !engineOff, let flag else { return .unknown }
    if flag && active == nil {
      burns.append(
        Burn(
          start: time, mileage: values[.odometer], before: values[.grams],
          source: demo ? "demo" : "018B",
          observedStart: lastInactive.map { (0...15).contains(time.timeIntervalSince($0)) }
            ?? false,
          peakPressure: values[.differential],
          peak: [values[.inlet], values[.outlet]].compactMap { $0 }.max()))
    }
    if flag, let activeType, var current = active {
      let kind: Burn.Kind = activeType ? .regenActive : .regenPassive
      current.kind = current.kind.map { $0 == kind ? kind : .regenMixed } ?? kind
      burns[burns.count - 1] = current
    }
    return flag ? .active : .inactive
  }
}
