import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

private struct ScanFile: Transferable {
  let scan: DTCScan
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { (file: ScanFile) in
      try file.scan.export()
    }.suggestedFileName("VolvoMonitor-DTC.json")
  }
}

struct FaultRow: View {
  @ObservedObject var vm: Monitor
  let fault: Fault
  var body: some View {
    VStack(alignment: .leading, spacing: 4) {
      Text(fault.code + " · " + vm.l(fault.category)).bold()
      Text(vm.l(fault.code) == fault.code ? vm.l("unknownCode") : vm.l(fault.code))
      Text(fault.time.formatted(date: .abbreviated, time: .standard)).font(.caption)
    }
  }
}

struct ScanSummary: View {
  @ObservedObject var vm: Monitor
  let scan: DTCScan
  var body: some View {
    VStack(alignment: .leading, spacing: 5) {
      Label(
        "DTC · " + vm.l(scan.status),
        systemImage: scan.completeDTC ? "checkmark.circle" : "questionmark.circle"
      )
      .font(.subheadline.bold())
      if scan.canReportEmpty {
        Text(vm.l("noCodes"))
      } else if !scan.faults.isEmpty {
        Text(scan.faults.map { $0.category + " · " + $0.code }.joined(separator: "   "))
          .monospaced()
      }
      if !scan.completeDTC { Text(vm.l("incompleteDTC")).font(.footnote) }
      if let code = scan.freezeCode {
        Text("Freeze Frame · " + code + " · " + vm.l(scan.freezeStatus)).font(.caption)
      }
    }
  }
}

struct ScanHistoryView: View {
  @ObservedObject var vm: Monitor
  var tripID: UUID? = nil
  @State private var search = ""
  var body: some View {
    let scans = vm.scanHistory
    let ids = Set(vm.history.first { $0.id == tripID }?.scans?.map(\.id) ?? [])
    let visible = scans.filter { (tripID == nil || ids.contains($0.id)) && $0.matches(search) }
    List {
      Section {
        Text(vm.l("scanRetention")).font(.footnote)
        if visible.isEmpty { Label(vm.l("noScans"), systemImage: "doc.text.magnifyingglass") }
        ForEach(visible) { scan in
          NavigationLink {
            ScanDetail(vm: vm, scan: scan)
          } label: {
            VStack(alignment: .leading, spacing: 7) {
              Text(scan.started.formatted(date: .abbreviated, time: .standard))
                .font(.headline).monospacedDigit()
              ScanSummary(vm: vm, scan: scan)
            }
          }
        }
      }
    }.navigationTitle(vm.l("dtcHistory"))
      .searchable(text: $search, prompt: vm.l("searchDTC"))
      .autocorrectionDisabled().textInputAutocapitalization(.characters)
  }
}

private struct ScanDetail: View {
  @ObservedObject var vm: Monitor
  let scan: DTCScan
  @State private var selectedID: UUID?
  var body: some View {
    let earlier = vm.scanHistory.filter { $0.started < scan.started }
    let previous = earlier.first { $0.id == selectedID } ?? earlier.first
    List {
      Section(scan.demo ? "DEMO · DTC" : "OBD-II · 7E8") {
        Text(scan.started.formatted(date: .abbreviated, time: .standard))
        ScanSummary(vm: vm, scan: scan)
        ShareLink(item: ScanFile(scan: scan), preview: SharePreview("Volvo Monitor · DTC")) {
          Label(vm.l("shareScan"), systemImage: "square.and.arrow.up")
        }
        Text(vm.l("scanPrivacy")).font(.caption).foregroundStyle(.secondary)
      }
      if let previous {
        Section(vm.l("scanComparison")) {
          Picker(
            vm.l("compare"), selection: Binding(get: { previous.id }, set: { selectedID = $0 })
          ) {
            ForEach(earlier) { other in
              Text(other.started.formatted(date: .abbreviated, time: .standard)).tag(other.id)
            }
          }
          Text(vm.l("compareNote")).font(.footnote)
        }
      }
      ForEach(Request.faults, id: \.text) { request in
        ScanCategory(vm: vm, scan: scan, previous: previous, category: request.text)
      }
      Section("Freeze Frame · 00") {
        Text(vm.l(scan.freezeStatus))
        if let code = scan.freezeCode {
          Text(code).bold()
          Text(vm.l(code) == code ? vm.l("unknownCode") : vm.l(code))
          ForEach(Metric.allCases.filter { scan.freeze[$0] != nil }) { m in
            LabeledContent(vm.l(m.rawValue), value: vm.format(m, scan.freeze[m]))
          }
          ForEach(
            Request.frozen.dropFirst().filter { scan.responses[$0.text] != .read }, id: \.text
          ) { request in
            LabeledContent(
              request.text, value: vm.l(scan.responses[request.text]?.rawValue ?? "scanSkipped"))
          }
        }
      }
    }.navigationTitle(vm.l("scanDetails")).navigationBarTitleDisplayMode(.inline)
  }
}

private struct ScanCategory: View {
  @ObservedObject var vm: Monitor
  let scan: DTCScan
  let previous: DTCScan?
  let category: String
  var body: some View {
    let codes = scan.faults.filter { $0.category == category }
    Section(category + " · " + vm.l(category)) {
      if scan.responses[category] == .read {
        if codes.isEmpty { Text(vm.l("noCodes")) }
        ForEach(codes) { fault in FaultRow(vm: vm, fault: fault) }
      } else {
        Text(vm.l(scan.responses[category]?.rawValue ?? "scanSkipped"))
      }
      if let previous {
        if let diff = scan.changes(from: previous, category: category) {
          if !diff.appeared.isEmpty {
            LabeledContent(vm.l("appeared"), value: diff.appeared.joined(separator: ", "))
          }
          if !diff.repeated.isEmpty {
            LabeledContent(vm.l("repeated"), value: diff.repeated.joined(separator: ", "))
          }
          if !diff.absent.isEmpty {
            LabeledContent(vm.l("absent"), value: diff.absent.joined(separator: ", "))
          }
        } else {
          Label(vm.l("cannotCompare"), systemImage: "questionmark.circle").font(.footnote)
        }
      }
    }
  }
}
