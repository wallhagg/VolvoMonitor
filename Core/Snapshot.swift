import Foundation

struct Snapshot: Codable, Hashable {
  let time: Date
  let demo: Bool
  let status: Regen
  let values: Values
  let language: String
  let imperial: Bool
  let custom: [Metric]
  let start: Date?
  init(time: Date, status: Regen, values: Values, p: Preferences, start: Date?) {
    self.time = time
    demo = p.mode == .demo
    self.status = status
    self.values = values
    language = p.language
    imperial = p.imperial
    custom = Array(p.widget.prefix(3))
    self.start = start
  }
  var expiry: Date { time.addingTimeInterval(30) }
  func live(at now: Date) -> Bool {
    status == .active && start != nil && time <= now && now < expiry
  }
  var preferences: Preferences {
    var p = Preferences()
    p.language = language
    p.imperial = imperial
    return p
  }
}
