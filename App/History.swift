import Charts
import SwiftUI

struct DPFView: View {
  @ObservedObject var vm: Monitor
  @State private var period = CycleAnalysis.Period.all
  @State private var anchor = Date()
  @State private var outcome: Regen?
  var body: some View {
    let analysis = CycleAnalysis(trips: vm.history, period: period, anchor: anchor)
    let selected = analysis.filtered(outcome).filter { $0.burn.end != nil }
    let lastEnd = vm.history.lazy.compactMap {
      $0.burns.last(where: { $0.result == .finished })?.end
    }.first
    return NavigationStack {
      List {
        Section(vm.l("status")) {
          LabeledContent(
            vm.l(vm.status.rawValue),
            value: vm.demo ? "DEMO" : vm.status == .unknown ? "—" : "ECU · 018B")
          if !vm.demo && vm.status == .unknown {
            Label(vm.l("noFlag"), systemImage: "info.circle").font(.footnote)
          }
          if vm.status == .active, let type = vm.trip?.vehicleReport?.observation(139)?.activeType {
            LabeledContent(vm.l("regenKind"), value: vm.l(type ? "regenActive" : "regenPassive"))
          }
          if let start = vm.trip?.active?.start, vm.status == .active { Text(start, style: .timer) }
          if let end = lastEnd {
            LabeledContent(vm.l("lastBurn")) { Text(end, style: .relative) }
          }
          ForEach([
            Metric.soot, .grams, .ash, .differential, .inlet, .outlet, .since, .trigger, .interval,
            .intervalMinutes,
          ]) { m in
            LabeledContent(vm.l(m.rawValue), value: vm.format(m))
          }
          if !vm.demo { Text(vm.l("sootNote")).font(.footnote) }
        }
        Section(vm.l("statistics")) {
          Picker(vm.l("period"), selection: $period) {
            ForEach(CycleAnalysis.Period.allCases, id: \.self) { p in
              Text(vm.l(p.rawValue)).tag(p)
            }
          }.pickerStyle(.segmented)
          if let range = analysis.range {
            DatePicker(
              vm.l("anchorDate"), selection: $anchor, in: ...Date(), displayedComponents: .date)
            Text(
              range.start.formatted(date: .abbreviated, time: .omitted) + " – "
                + range.end.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted)
            )
            .font(.caption).foregroundStyle(.secondary)
          }
          ForEach([Regen.finished, .interrupted, .unknown], id: \.self) { state in
            LabeledContent(vm.l(state.rawValue), value: String(analysis.filtered(state).count))
          }
          LabeledContent(
            vm.l("meanTime") + " (n = \(analysis.durations.count))",
            value: vm.format(.runtime, CycleAnalysis.mean(analysis.durations)))
          LabeledContent(
            vm.l("interval") + " (n = \(analysis.intervals.count))",
            value: vm.format(.interval, CycleAnalysis.mean(analysis.intervals)))
          Text(vm.l("cycleStatsNote")).font(.footnote).foregroundStyle(.secondary)
        }
        Section(vm.l("cycleHistory")) {
          Picker(vm.l("cycleResult"), selection: $outcome) {
            Text(vm.l("all")).tag(nil as Regen?)
            ForEach([Regen.finished, .interrupted, .unknown], id: \.self) { state in
              Text(vm.l(state.rawValue)).tag(Optional(state))
            }
          }
          if selected.isEmpty {
            Label(vm.l("noCycles"), systemImage: "calendar")
          } else {
            CycleShare(vm: vm, cycles: selected)
            ForEach(selected) { event in
              NavigationLink {
                CycleDetail(vm: vm, event: event)
              } label: {
                VStack(alignment: .leading, spacing: 5) {
                  Label(
                    vm.l(event.burn.result.rawValue),
                    systemImage: event.burn.result == .finished
                      ? "checkmark.circle" : "questionmark.circle"
                  )
                  .font(.headline)
                  Text(
                    event.burn.start.formatted() + " · " + vm.format(.runtime, event.burn.duration)
                  )
                  .font(.subheadline).monospacedDigit()
                  if event.burn.observedStart != true {
                    Text(vm.l("partialCycle")).font(.caption).foregroundStyle(.secondary)
                  }
                }
              }
            }
          }
        }
      }.navigationTitle("DPF")
    }
  }
}

struct HistoryView: View {
  @ObservedObject var vm: Monitor
  @State private var link: URL?
  @State private var exportingCSV: Bool?
  var body: some View {
    NavigationStack {
      List {
        NavigationLink {
          TripReportView(vm: vm)
        } label: {
          Label(vm.l("journeyReport"), systemImage: "chart.bar.xaxis")
        }
        NavigationLink {
          EventJournalView(vm: vm)
        } label: {
          Label(vm.l("journalTitle"), systemImage: "list.bullet.rectangle")
        }
        Section(vm.l("exportArchive")) {
          HStack {
            Button("CSV") { exportingCSV = true }
            Button("JSON") { exportingCSV = false }
            if exportingCSV != nil { ProgressView() }
            if let link { ShareLink(item: link) }
          }.buttonStyle(.bordered).disabled(exportingCSV != nil)
            .task(id: exportingCSV) {
              guard let csv = exportingCSV else { return }
              link = nil
              link = await vm.export(csv: csv)
              exportingCSV = nil
            }
        }
        if !vm.demo { Text(vm.l("privacyReport")).font(.footnote) }
        ForEach(vm.history) { trip in
          NavigationLink {
            Comparison(vm: vm, first: trip)
          } label: {
            VStack(alignment: .leading) {
              Text(trip.start.formatted()).bold()
              Text(
                vm.format(.since, trip.measuredDistance) + " · DPF × " + String(trip.burns.count))
              if trip.gaps > 0 { Label(vm.l("gap"), systemImage: "pause.circle") }
            }
          }
        }
      }.navigationTitle(vm.l("history")).onChange(of: vm.demo) { link = nil }
    }
  }
}
struct Comparison: View {
  @ObservedObject var vm: Monitor
  let first: Trip
  @State private var second: UUID?
  @State private var metric = Metric.speed
  @State private var x: Double?
  @State private var lines = [PlotLine]()
  @State private var loading = false
  var selected: [Trip] { [first] + vm.history.filter { $0.id == second } }
  var body: some View {
    List {
      Picker(vm.l("compare"), selection: $second) {
        Text("—").tag(nil as UUID?)
        ForEach(vm.history.filter { $0.id != first.id }) { t in
          Text(t.start.formatted()).tag(Optional(t.id))
        }
      }
      Picker(vm.l("metric"), selection: $metric) {
        ForEach(Metric.allCases) { m in Text(vm.l(m.rawValue)).tag(m) }
      }
      if loading {
        ProgressView()
      } else {
        ReadingPlot(vm: vm, lines: lines, selection: $x)
      }
      ForEach(selected) { t in
        Section(title(t)) {
          NavigationLink(vm.l("journalTitle")) { EventJournalView(vm: vm, tripID: t.id) }
          if t.scans?.isEmpty == false {
            NavigationLink(vm.l("dtcHistory")) { ScanHistoryView(vm: vm, tripID: t.id) }
          }
          if let code = t.freezeCode, t.scans == nil {
            Text("Freeze Frame · " + code)
            ForEach(Metric.allCases.filter { t.freeze[$0] != nil }) { m in
              LabeledContent(vm.l(m.rawValue), value: vm.format(m, t.freeze[m]))
            }
          }
          if let report = t.vehicleReport {
            NavigationLink(vm.l("reportTitle")) { VehicleReportView(vm: vm, archived: report) }
          }
          LabeledContent(vm.l("distance"), value: vm.format(.since, t.measuredDistance))
          LabeledContent(vm.l("runtime"), value: vm.format(.runtime, t.engine))
          LabeledContent(
            vm.l("driving"), value: vm.format(.runtime, t.speedSeconds > 0 ? t.driving : nil))
          FuelRows(vm: vm, totals: TripTotals([t]))
          ForEach(
            [
              Metric.speed, .coolant, .oil, .inlet, .outlet, .ambient, .intake, .egt1, .egt2, .egt3,
              .egt4,
            ].filter { t.peaks[$0] != nil }
          ) { m in
            LabeledContent(
              vm.l(m.rawValue),
              value: "Ø " + vm.format(m, m == .speed ? t.meanSpeed : t.mean(m)) + " · max "
                + vm.format(m, t.peaks[m]))
          }
          Text("DPF × " + String(t.burns.count) + " · " + vm.l("gap") + " × " + String(t.gaps))
          ForEach(t.faults) { f in
            Text(f.code + " · " + vm.l(f.category) + " · " + f.time.formatted())
          }
        }
      }
    }.task(id: metric.id + (second?.uuidString ?? "") + String(vm.p.imperial)) {
      loading = true
      x = nil
      var plots = [PlotLine]()
      for t in selected {
        let samples = await vm.samples(t.id, from: t.start, through: t.last)
        guard !Task.isCancelled else { return }
        plots.append(
          PlotLine(
            title: title(t), metric: metric, samples: samples, start: t.start,
            end: t.last, imperial: vm.p.imperial))
      }
      lines = plots
      loading = false
    }
  }
  func title(_ trip: Trip) -> String {
    (trip.id == first.id ? "A · " : "B · ") + trip.start.formatted()
  }
}
