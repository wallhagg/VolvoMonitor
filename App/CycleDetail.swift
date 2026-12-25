import Charts
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

private struct CycleCSV: Transferable {
  let cycles: [Cycle]
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .commaSeparatedText) { (file: CycleCSV) in
      try CycleExport.data(file.cycles, csv: true)
    }.suggestedFileName("VolvoMonitor-DPF.csv")
  }
}
private struct CycleJSON: Transferable {
  let cycles: [Cycle]
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { (file: CycleJSON) in
      try CycleExport.data(file.cycles, csv: false)
    }.suggestedFileName("VolvoMonitor-DPF.json")
  }
}
struct CycleShare: View {
  @ObservedObject var vm: Monitor
  let cycles: [Cycle]
  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack {
        Text(vm.l("exportCycles") + " (\(cycles.count))")
        Spacer()
        ShareLink(item: CycleCSV(cycles: cycles), preview: SharePreview("DPF · CSV")) {
          Text("CSV")
        }
        ShareLink(item: CycleJSON(cycles: cycles), preview: SharePreview("DPF · JSON")) {
          Text("JSON")
        }
      }.buttonStyle(.bordered)
      Text(vm.l("cyclePrivacy")).font(.caption).foregroundStyle(.secondary)
    }
  }
}

struct PlotLine: Identifiable {
  let title: String
  let metric: Metric
  let points: [TracePoint]
  let unit: String
  var id: String { title }
  init(title: String, metric: Metric, samples: [Sample], start: Date, end: Date, imperial: Bool) {
    self.title = title
    self.metric = metric
    self.unit = metric.converted(1, imperial: imperial)?.unit ?? metric.unit
    points = Trace.points(samples, metric: metric, start: start, end: end, imperial: imperial)
  }
}

struct ReadingPlot: View {
  @ObservedObject var vm: Monitor
  let lines: [PlotLine]
  @Binding var selection: Double?
  var body: some View {
    if let first = lines.first(where: { !$0.points.isEmpty }) {
      Chart {
        ForEach(lines) { line in
          ForEach(line.points) { point in
            LineMark(
              x: .value("s", point.seconds), y: .value(first.unit, point.value),
              series: .value("Series", line.title + "#" + String(point.segment))
            )
            .foregroundStyle(by: .value("Series", line.title))
            .symbol(by: .value("Series", line.title))
            .symbolSize(line.points.count <= 200 ? 18 : 3)
          }
        }
        if let selection { RuleMark(x: .value("s", selection)).foregroundStyle(.secondary) }
      }
      .frame(height: 220).chartXSelection(value: $selection)
      .chartXAxisLabel("s").chartYAxisLabel(first.unit)
      if let selection {
        ForEach(lines) { line in
          if let p = line.points.min(by: {
            abs($0.seconds - selection) < abs($1.seconds - selection)
          }),
            abs(p.seconds - selection) < 6
          {
            LabeledContent(
              line.title + " · " + vm.format(.runtime, p.seconds),
              value: vm.format(line.metric, p.raw))
          } else {
            LabeledContent(line.title, value: "—")
          }
        }
      }
    } else {
      Text(vm.l("unavailable"))
    }
  }
}

struct CycleDetail: View {
  @ObservedObject var vm: Monitor
  let event: Cycle
  @State private var samples: [Sample]?
  @State private var metric = Metric.inlet
  @State private var selection: Double?
  private var burn: Burn { event.burn }
  private let options: [Metric] = [
    .inlet, .differential, .speed, .rpm, .trigger, .oil, .coolant, .grams,
  ]
  var body: some View {
    List {
      Section(vm.l("cycleResult")) {
        Text(vm.l(burn.result.rawValue)).font(.title2.bold())
        Text(vm.l(burn.confidence) + " · " + burn.source).font(.footnote)
        if let kind = burn.kind { LabeledContent(vm.l("regenKind"), value: vm.l(kind.rawValue)) }
        if burn.observedStart != true { Label(vm.l("partialCycle"), systemImage: "info.circle") }
        LabeledContent(
          vm.l("firstSeen"), value: burn.start.formatted(date: .abbreviated, time: .standard))
        if let end = burn.end {
          LabeledContent(
            vm.l("lastSeen"), value: end.formatted(date: .abbreviated, time: .standard))
        }
        LabeledContent(vm.l("observedTime"), value: vm.format(.runtime, burn.duration))
      }
      Section(vm.l("cyclePlot")) {
        if let samples {
          if samples.isEmpty {
            Text(vm.l("noCycleSamples"))
          } else {
            Picker(vm.l("metric"), selection: $metric) {
              ForEach(options) { m in
                Text(vm.l(m == .inlet ? "dpfTemperatures" : m.rawValue)).tag(m)
              }
            }.onChange(of: metric) { selection = nil }
            ReadingPlot(vm: vm, lines: plots(samples), selection: $selection)
            Text(vm.l("plotNote")).font(.caption).foregroundStyle(.secondary)
          }
        } else {
          ProgressView()
        }
      }
      Section(vm.l("measurements")) {
        LabeledContent(
          vm.l("odometer"),
          value: vm.format(.odometer, burn.mileage) + " → " + vm.format(.odometer, burn.endMileage))
        LabeledContent(vm.l("distance"), value: vm.format(.since, burn.distance))
        LabeledContent("Ø " + vm.l("speed"), value: vm.format(.speed, burn.mean))
        LabeledContent(
          vm.l("grams"),
          value: vm.format(.grams, burn.before) + " → " + vm.format(.grams, burn.after))
        LabeledContent(vm.l("peakDPF"), value: vm.format(.inlet, burn.peak))
        LabeledContent(
          "Max · " + vm.l("differential"), value: vm.format(.differential, burn.peakPressure))
      }
      Section { CycleShare(vm: vm, cycles: [event]) }
    }.navigationTitle(vm.l("cycleDetail")).navigationBarTitleDisplayMode(.inline)
      .task(id: event.id) {
        guard let stop = burn.end else {
          samples = []
          return
        }
        let data = await vm.samples(event.tripID, from: burn.start, through: stop)
        guard !Task.isCancelled else { return }
        samples = data
        metric =
          options.first { m in
            data.contains { $0.values[m] != nil || (m == .inlet && $0.values[.outlet] != nil) }
          } ?? .inlet
      }
  }
  private func plots(_ data: [Sample]) -> [PlotLine] {
    let metrics: [Metric] = metric == .inlet ? [.inlet, .outlet] : [metric]
    return metrics.map { m in
      PlotLine(
        title: vm.l(m.rawValue), metric: m, samples: data, start: burn.start,
        end: burn.end ?? burn.start, imperial: vm.p.imperial)
    }
  }
}
