import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

private struct IssueFile: Transferable {
  let issue: MonitoringIssue
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { (file: IssueFile) in
      try file.issue.export()
    }.suggestedFileName("VolvoMonitor-OBD-error.json")
  }
}

struct MonitoringIssueSection: View {
  let vm: Monitor
  let issue: MonitoringIssue
  var body: some View {
    let detail = issue.details
    Section(vm.l("lastMonitoringIssue")) {
      VStack(alignment: .leading, spacing: 6) {
        Text(issue.time.formatted(date: .abbreviated, time: .standard))
          .font(.caption).foregroundStyle(.secondary)
        Text(vm.l(detail.effect.rawValue)).bold()
        Text(vm.l(detail.reason))
        Text(vm.l(detail.step)).font(.footnote)
        if let command = detail.command {
          Text(vm.l("lastRequest") + " · " + command).font(.subheadline.monospaced())
        }
        if let service = detail.service {
          Text(GATT.title(service)).font(.caption.monospaced())
        }
      }
      ShareLink(
        item: IssueFile(issue: issue), preview: SharePreview("Volvo Monitor · OBD-II")
      ) {
        Label(vm.l("shareIssue"), systemImage: "square.and.arrow.up")
      }
      Text(vm.l("issuePrivacy")).font(.caption).foregroundStyle(.secondary)
    }
  }
}

private struct ReportFile: Transferable {
  let snapshot: VehicleReport
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { (file: ReportFile) in
      try file.snapshot.export()
    }.suggestedFileName("VolvoMonitor-OBD.json")
  }
}

struct VehicleReportView: View {
  @ObservedObject var vm: Monitor
  var archived: VehicleReport? = nil
  private var report: VehicleReport? {
    archived ?? vm.trip?.vehicleReport ?? vm.history.first?.vehicleReport
  }
  var body: some View {
    List {
      Section(vm.l("vehicleProfile")) {
        Text("Volvo V40 II · 2012 · D4 · 130 kW")
        Text("D5204T4 · Bosch EDC17CP48").bold()
        Label(vm.l("unconfirmed"), systemImage: "questionmark.circle")
        Text(vm.l("blocked")).font(.footnote)
      }
      if let report {
        if let issue = report.lastIssue { MonitoringIssueSection(vm: vm, issue: issue) }
        Section(vm.l("sessionReport")) {
          Text(
            report.started.formatted() + " · " + report.transport.rawValue.uppercased() + " · "
              + report.responseID)
          Text(vm.l("reportNote")).font(.footnote)
          ShareLink(
            item: ReportFile(snapshot: report), preview: SharePreview("Volvo Monitor · OBD-II")
          ) {
            Label(vm.l("shareReport"), systemImage: "square.and.arrow.up")
          }
          Text(vm.l("privacyReport")).font(.caption).foregroundStyle(.secondary)
        }
        Section("CALID · 09 04") {
          Text(vm.l("calibrationNote")).font(.footnote)
          if report.calibrationState == .read {
            Text(report.calibrationIDs.joined(separator: "\n")).monospaced().textSelection(.enabled)
          } else if archived == nil && vm.trip?.vehicleReport != nil
            && report.calibrationState == .notRequested
          {
            Button(vm.l(vm.calibrationPending ? "scanning" : "readCalibration")) {
              vm.calibrationPending = true
            }.disabled(!vm.connected || vm.demo || vm.calibrationPending)
          } else {
            Text(vm.l(report.calibrationState.rawValue))
          }
        }
        Section("DPF") {
          let flag = report.observation(139)?.regeneration
          LabeledContent(
            vm.l("status"),
            value: flag.map { vm.l($0 ? "active" : "inactive") }
              ?? vm.l(report.outcome(139, flag: true).rawValue))
          if let type = report.observation(139)?.activeType {
            LabeledContent(vm.l("regenKind"), value: vm.l(type ? "regenActive" : "regenPassive"))
          }
          sensor(139, report)
          sensor(122, report)
          sensor(124, report)
          Text(vm.l("sootNote")).font(.footnote)
        }
        Section(vm.l("turbo")) {
          sensor(112, report)
          Text(vm.l("boostNote")).font(.footnote)
        }
        Section("EGT · 01 78") {
          sensor(120, report)
          Text(vm.l("egtNote")).font(.footnote)
        }
        Section(vm.l("measurements")) {
          ForEach(Request.sensors.filter { ![112, 120, 122, 124, 139].contains($0) }, id: \.self) {
            id in
            sensor(id, report)
          }
        }
      } else {
        Label(vm.l("connectReport"), systemImage: "car.side")
      }
    }.navigationTitle(vm.l("reportTitle")).navigationBarTitleDisplayMode(.inline)
  }

  @ViewBuilder private func sensor(_ id: Int, _ report: VehicleReport) -> some View {
    let entry = report.observation(id)
    let fields = (OBD.metrics[id] ?? []).filter { !$0.calculated || $0 == .boostDeviation }
    VStack(alignment: .leading, spacing: 6) {
      HStack {
        Text(VehicleReport.key(id)).bold().monospaced()
        Spacer()
        if let entry { Text(entry.time.formatted(date: .abbreviated, time: .standard)) }
      }.font(.caption).foregroundStyle(.secondary)
      ForEach(fields) { metric in
        let value = entry?.fields[metric.rawValue]
        let label = vm.l(metric.rawValue) + (metric.calculated ? " · " + vm.l("derived") : "")
        LabeledContent(
          label,
          value: value.map { vm.format(metric, $0) }
            ?? vm.l(report.outcome(id, metric: metric).rawValue))
      }
      if let payload = entry?.payload {
        DisclosureGroup(vm.l("payload")) {
          Text(payload).monospaced().textSelection(.enabled)
        }.font(.caption)
      }
    }
  }
}
