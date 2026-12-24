import ActivityKit
import Foundation

struct Regeneration: ActivityAttributes {
  typealias ContentState = Snapshot
  var started: Date
}
extension Snapshot {
  static var shared: UserDefaults? {
    guard let id = Bundle.main.object(forInfoDictionaryKey: "SharedGroup") as? String,
      FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) != nil
    else { return nil }
    return UserDefaults(suiteName: id)
  }
}
