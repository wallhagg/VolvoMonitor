import Foundation

enum Alert: String, CaseIterable, Codable {
  case startDPF, endDPF, interruptedDPF, hotCoolant, hotOil, lowBattery, newFault, disconnected
}
struct Preferences: Codable {
  var mode = Mode.demo
  var language = "pl"
  var imperial = false
  var order: [Metric] = [.speed, .rpm, .coolant, .oil, .boost, .volts]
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
  var live = true
  func alarm(_ metric: Metric, _ value: Double?) -> Bool {
    guard let value else { return false }
    switch metric {
    case .coolant: return value > coolant
    case .oil: return value > oil
    case .volts: return value < volts
    default: return false
    }
  }
  func label(_ key: String) -> String {
    guard let path = Bundle.main.path(forResource: language, ofType: "lproj"),
      let bundle = Bundle(path: path)
    else { return key }
    return bundle.localizedString(forKey: key, value: nil, table: nil)
  }
}
