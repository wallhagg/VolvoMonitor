import AVFoundation
import ActivityKit
import Foundation
import UserNotifications
import WidgetKit

private final class ForegroundAlerts: NSObject, UNUserNotificationCenterDelegate {
  func userNotificationCenter(
    _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler([.banner, .list])
  }
}

@MainActor final class Delivery {
  private let foreground = ForegroundAlerts()
  init() { UNUserNotificationCenter.current().delegate = foreground }

  private let voice = AVSpeechSynthesizer()
  private var sent = [String: Date]()
  private var previous: Snapshot?
  private var pending: Task<Void, Never>?
  private var lastReload = Date.distantPast
  func notify(_ event: Alert, p: Preferences) {
    let id = p.mode.rawValue + event.rawValue
    guard p.alerts.contains(event), Date.now.timeIntervalSince(sent[id] ?? .distantPast) >= 60
    else { return }
    sent[id] = Date()
    let content = UNMutableNotificationContent()
    content.title = p.mode == .demo ? "Volvo Monitor · DEMO" : "Volvo Monitor"
    content.body = p.label(event.rawValue)
    UNUserNotificationCenter.current().add(
      UNNotificationRequest(identifier: id, content: content, trigger: nil)
    ) { _ in }
    if p.speak && !voice.isSpeaking
      && !AVAudioSession.sharedInstance().secondaryAudioShouldBeSilencedHint
    {
      let utterance = AVSpeechUtterance(
        string: (p.mode == .demo ? "Demo. " : "") + p.label(event.rawValue))
      utterance.voice = AVSpeechSynthesisVoice(language: p.language == "pl" ? "pl-PL" : "en-US")
      voice.speak(utterance)
    }
  }
  func publish(_ s: Snapshot, enabled: Bool, force: Bool = false) {
    let changed = previous?.status != s.status || previous?.demo != s.demo
    guard force || changed || s.time.timeIntervalSince(previous?.time ?? .distantPast) >= 10 else {
      return
    }
    previous = s
    Snapshot.shared?.set(try? JSONEncoder().encode(s), forKey: "snapshot")
    if force || changed || s.time.timeIntervalSince(lastReload) >= 300 {
      WidgetCenter.shared.reloadAllTimelines()
      lastReload = s.time
    }
    let prior = pending
    pending = Task {
      await prior?.value
      let show = enabled && s.live(at: Date()) && ActivityAuthorizationInfo().areActivitiesEnabled
      let content = ActivityContent(state: s, staleDate: s.expiry)
      var found = false
      for activity in Activity<Regeneration>.activities {
        if show && activity.attributes.started == s.start && !found {
          await activity.update(content)
          found = true
        } else {
          await activity.end(nil, dismissalPolicy: .immediate)
        }
      }
      if show && !found, let start = s.start {
        _ = try? Activity.request(
          attributes: Regeneration(started: start), content: content, pushType: nil)
      }
    }
  }
}
