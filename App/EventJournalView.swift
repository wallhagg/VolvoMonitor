import SwiftUI
import UIKit
import UserNotifications

struct EventJournalView: View {
  let vm: Monitor
  var tripID: UUID? = nil
  @State private var history = [Trip]()
  @State private var filter = EventJournal.Filter.all
  @State private var period = CycleAnalysis.Period.all
  @State private var anchor = Date()

  var body: some View {
    let journal = EventJournal(
      history, demo: vm.demo, tripID: tripID, filter: filter, period: period, anchor: anchor)
    List {
      Section {
        if tripID == nil {
          Picker(vm.l("period"), selection: $period) {
            ForEach(CycleAnalysis.Period.allCases, id: \.self) { Text(vm.l($0.rawValue)).tag($0) }
          }.pickerStyle(.segmented)
          if period != .all {
            DatePicker(
              vm.l("anchorDate"), selection: $anchor, in: ...Date(), displayedComponents: .date)
          }
        }
        Picker(vm.l("eventType"), selection: $filter) {
          ForEach(EventJournal.Filter.allCases, id: \.self) { Text(vm.l($0.rawValue)).tag($0) }
        }
        Text(vm.l("journalNote")).font(.footnote).foregroundStyle(.secondary)
        if journal.hasLegacy {
          Label(vm.l("journalLegacy"), systemImage: "info.circle").font(.footnote)
        }
        if journal.omitted > 0 {
          Label(
            vm.l("journalOmitted") + " · \(journal.omitted)", systemImage: "clock.arrow.circlepath"
          ).font(.footnote)
        }
      }
      Section(vm.l("journalTitle") + " · \(journal.entries.count)") {
        if journal.entries.isEmpty {
          Label(vm.l("noEvents"), systemImage: "calendar")
        }
        ForEach(journal.entries) { entry in
          JournalRow(vm: vm, entry: entry)
        }
      }
    }
    .navigationTitle(vm.l("journalTitle")).navigationBarTitleDisplayMode(.inline)
    .onReceive(vm.$history) { history = $0 }
  }
}

private struct JournalRow: View {
  let vm: Monitor
  let entry: EventJournal.Entry

  private func stamp(_ date: Date) -> String {
    date.formatted(date: .abbreviated, time: .standard)
  }

  var body: some View {
    switch entry.detail {
    case .threshold(let episode):
      DisclosureGroup {
        episodeDetails(episode)
      } label: {
        VStack(alignment: .leading, spacing: 6) {
          Label(
            vm.l(episode.metric.rawValue) + " · " + vm.format(episode.metric, episode.extreme),
            systemImage: "exclamationmark.triangle.fill"
          )
          .font(.headline).foregroundStyle(episode.end == nil ? Color.red : Color.primary)
          Text(vm.l(episode.end?.rawValue ?? "eventOngoing")).font(.subheadline)
          Text(stamp(entry.time)).font(.caption).foregroundStyle(.secondary)
        }
      }
    case .cycle(let burn):
      if burn.end != nil {
        NavigationLink {
          CycleDetail(vm: vm, event: Cycle(tripID: entry.tripID, burn: burn))
        } label: {
          cycleLabel(burn)
        }
      } else {
        cycleLabel(burn)
      }
    case .fault(let fault):
      if vm.history.first(where: { $0.id == entry.tripID })?.scans?.isEmpty == false {
        NavigationLink {
          ScanHistoryView(vm: vm, tripID: entry.tripID)
        } label: {
          FaultRow(vm: vm, fault: fault)
        }
      } else {
        FaultRow(vm: vm, fault: fault)
      }
    case .gap:
      VStack(alignment: .leading, spacing: 4) {
        Label(vm.l("gap"), systemImage: "pause.circle").font(.headline)
        Text(stamp(entry.time)).font(.caption).foregroundStyle(.secondary)
      }
    }
  }

  private func cycleLabel(_ burn: Burn) -> some View {
    VStack(alignment: .leading, spacing: 4) {
      Label("DPF · " + vm.l(burn.result.rawValue), systemImage: "aqi.medium").font(.headline)
      Text(stamp(entry.time)).font(.caption).foregroundStyle(.secondary)
      if burn.observedStart != true { Text(vm.l("partialCycle")).font(.caption) }
    }
  }

  @ViewBuilder private func episodeDetails(_ e: ThresholdEpisode) -> some View {
    LabeledContent(
      vm.l("warning"), value: (e.metric == .volts ? "< " : "> ") + vm.format(e.metric, e.limit))
    LabeledContent(
      vm.l(e.metric == .volts ? "eventMin" : "eventMax"), value: vm.format(e.metric, e.extreme))
    LabeledContent(vm.l("samplesCount"), value: String(e.samples))
    LabeledContent(vm.l("lastViolation"), value: stamp(e.last))
    if let date = e.normalAt, let value = e.normalValue {
      LabeledContent(vm.l("returnReading"), value: vm.format(e.metric, value))
      Text(stamp(date)).font(.caption).foregroundStyle(.secondary)
    } else if e.end != nil {
      Text(vm.l("noReturnReading")).font(.footnote).foregroundStyle(.secondary)
    }
  }
}

/// Explicit, local permission check and test. No OBD connection or trip is needed.
struct NotificationAccessView: View {
  @ObservedObject var vm: Monitor
  @Environment(\.scenePhase) private var phase
  @Environment(\.openURL) private var openURL
  @State private var status: UNAuthorizationStatus?
  @State private var busy = false
  @State private var feedback: String?

  private var statusKey: String {
    switch status {
    case .authorized: return "notificationsAllowed"
    case .denied: return "notificationsDenied"
    case .provisional, .ephemeral: return "notificationsLimited"
    case .notDetermined: return "notificationsUndecided"
    default: return "unavailable"
    }
  }

  var body: some View {
    LabeledContent(vm.l("systemNotifications"), value: vm.l(statusKey))
      .task(id: phase) {
        if phase == .active { await updateStatus() }
      }
    if status == .notDetermined {
      Button(vm.l("permission")) { requestAccess() }.disabled(busy)
    } else if status != nil {
      Button(vm.l("notificationSettings")) {
        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
      }
      if status == .authorized || status == .provisional || status == .ephemeral {
        Button(vm.l("notificationTest")) { sendTest() }
          .disabled(busy || vm.running || vm.testing)
        Text(vm.l("notificationNote")).font(.caption).foregroundStyle(.secondary)
      }
    }
    if let feedback { Text(vm.l(feedback)).font(.footnote) }
  }

  private func updateStatus() async {
    let settings = await UNUserNotificationCenter.current().notificationSettings()
    status = settings.authorizationStatus
    if status == .denied { feedback = nil }
  }

  private func requestAccess() {
    busy = true
    Task {
      defer { busy = false }
      do {
        _ = try await UNUserNotificationCenter.current().requestAuthorization(options: [
          .alert, .sound,
        ])
        await updateStatus()
      } catch { feedback = "notificationError" }
    }
  }

  private func sendTest() {
    busy = true
    feedback = nil
    Task {
      defer { busy = false }
      let content = UNMutableNotificationContent()
      content.title = "Volvo Monitor"
      content.body = vm.l("notificationTestBody")
      let request = UNNotificationRequest(identifier: "local-test", content: content, trigger: nil)
      do {
        try await UNUserNotificationCenter.current().add(request)
        feedback = "notificationAccepted"
      } catch {
        await updateStatus()
        feedback = "notificationError"
      }
    }
  }
}
