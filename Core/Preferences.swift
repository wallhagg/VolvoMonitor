import Foundation

enum Alert: String, CaseIterable, Codable {
  case startDPF, endDPF, interruptedDPF, hotCoolant, hotOil, lowBattery, newFault, disconnected
}
enum DashboardPage: String, Codable, CaseIterable {
  case drivingPage, enginePage, filterPage, fuelPage
  var defaults: [Metric] {
    switch self {
    case .drivingPage: return [.speed, .rpm, .coolant, .oil, .boost, .volts]
    case .enginePage:
      return [.rpm, .load, .boostTarget, .boostActual, .boostDeviation, .rail, .oil, .coolant]
    case .filterPage: return [.differential, .since, .inlet, .outlet, .trigger, .interval]
    case .fuelPage: return [.consumption, .average, .rate, .speed, .rail, .railTarget]
    }
  }
}

struct Preferences: Codable {
  var mode = Mode.demo
  var language = "pl"
  var imperial = false
  // Keep the 1.4 key for the original dashboard. Optional keys migrate existing settings.
  var order = DashboardPage.drivingPage.defaults
  private var page: DashboardPage?
  private var layouts: [String: [Metric]]?
  var largeTiles: Bool?
  var selectedPage: DashboardPage {
    get { page ?? .drivingPage }
    set { page = newValue }
  }
  var tiles: [Metric] {
    get {
      if selectedPage == .drivingPage { return order }
      return layouts?[selectedPage.rawValue] ?? selectedPage.defaults
    }
    set {
      var seen = Set<Metric>()
      let unique = newValue.filter { seen.insert($0).inserted }
      if selectedPage == .drivingPage {
        order = unique
      } else {
        let key = selectedPage.rawValue
        if layouts == nil { layouts = [:] }
        layouts?[key] = unique
      }
    }
  }
  var displayedTiles: [Metric] {
    largeTiles == true ? Array(tiles.prefix(3)) : tiles
  }
  mutating func resetPage() { tiles = selectedPage.defaults }
  static let watchedMetrics: [Metric] = [.coolant, .oil, .volts]
  func threshold(_ metric: Metric) -> Double? {
    switch metric {
    case .coolant: return coolant
    case .oil: return oil
    case .volts: return volts
    default: return nil
    }
  }
  var widget: [Metric] = [.rpm, .speed, .boost]
  var periods: [Metric: Int] = [:]
  var alerts: Set<Alert> = []
  var speak = false
  var coolant = 105.0, oil = 125.0, volts = 11.8
  var days = 30
  var host = "192.168.0.10"
  var port = 35000
  var bluetooth: UUID?
  var name = ""
  var profile = 0
  // The old default FFF0 is checked first. Keep explicit non-default selections.
  private var automaticGATT: Bool?
  var usesAutomaticGATT: Bool { automaticGATT ?? (profile == 0) }
  var gattSelection: Int {
    get { usesAutomaticGATT ? -1 : profile }
    set {
      automaticGATT = newValue == -1
      profile = newValue == -1 ? 0 : newValue
    }
  }
  var live = true
  func alarm(_ metric: Metric, _ value: Double?) -> Bool {
    guard let value, value.isFinite, let limit = threshold(metric) else { return false }
    return metric == .volts ? value < limit : value > limit
  }
  func label(_ key: String) -> String {
    guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
      let bundle = Bundle(path: path)
    else { return key }
    return bundle.localizedString(forKey: key, value: nil, table: nil)
  }
}
