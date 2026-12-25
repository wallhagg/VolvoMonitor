import Charts
import SwiftUI

struct DPFView: View {
  @ObservedObject var vm: Monitor
  @State private var period = 0
  var body: some View {
    let all = vm.history.flatMap(\.burns).sorted { $0.start < $1.start }
    let units: [Calendar.Component] = [.weekOfYear, .month, .year]
    let burns = all.filter {
      period == 0
        || Calendar.current.isDate($0.start, equalTo: Date(), toGranularity: units[period - 1])
    }
    let completed = burns.filter { $0.result == .finished }
    let intervals = zip(completed, completed.dropFirst()).compactMap { a, b -> Double? in
      guard let x = a.mileage, let y = b.mileage, y >= x else { return nil }
      return y - x
    }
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
          if let end = all.last(where: { $0.result == .finished })?.end {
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
            ForEach(0..<4) { i in Text(vm.l(["all", "week", "month", "year"][i])).tag(i) }
          }.pickerStyle(.segmented)
          LabeledContent(vm.l("finished"), value: String(completed.count))
          LabeledContent(
            vm.l("interrupted"), value: String(burns.filter { $0.result == .interrupted }.count))
          LabeledContent(
            vm.l("meanTime"), value: vm.format(.runtime, mean(completed.compactMap(\.duration))))
          LabeledContent(vm.l("interval"), value: vm.format(.interval, mean(intervals)))
        }
        ForEach(Array(burns.reversed())) { burn in
          DisclosureGroup(burn.start.formatted() + " · " + vm.l(burn.result.rawValue)) {
            Text(burn.source + " · " + vm.l(burn.confidence))
            if let end = burn.end { Text(end.formatted()) }
            LabeledContent(vm.l("duration"), value: vm.format(.runtime, burn.duration))
            LabeledContent(vm.l("odometer"), value: vm.format(.odometer, burn.mileage))
            LabeledContent(vm.l("distance"), value: vm.format(.since, burn.distance))
            LabeledContent(
              vm.l("grams"),
              value: vm.format(.grams, burn.before) + " → " + vm.format(.grams, burn.after))
            LabeledContent("Max EGT", value: vm.format(.inlet, burn.peak))
            LabeledContent("Ø " + vm.l("speed"), value: vm.format(.speed, burn.mean))
          }
        }
      }.navigationTitle("DPF")
    }
  }
  func mean(_ a: [Double]) -> Double? { a.isEmpty ? nil : a.reduce(0, +) / Double(a.count) }
}

struct HistoryView: View {
  @ObservedObject var vm: Monitor
  @State private var link: URL?
  @State private var exportingCSV: Bool?
  var body: some View {
    NavigationStack {
      List {
        Section {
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
private struct Point: Identifiable {
  let id = UUID()
  let x, y: Double
  let series, group: String
}
struct Comparison: View {
  @ObservedObject var vm: Monitor
  let first: Trip
  @State private var second: UUID?
  @State private var metric = Metric.speed
  @State private var x: Double?
  @State private var points = [Point]()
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
      if points.isEmpty {
        Text(vm.l("unavailable"))
      } else {
        Chart {
          ForEach(points) { p in
            LineMark(
              x: .value("s", p.x), y: .value(metric.unit, p.y), series: .value("Series", p.group)
            )
            .foregroundStyle(by: .value("Trip", p.series))
          }
          if let x { RuleMark(x: .value("s", x)).foregroundStyle(.secondary) }
        }.frame(height: 230).chartXSelection(value: $x).chartXAxisLabel("s").chartYAxisLabel(
          metric.unit)
        if let x {
          ForEach(selected) { t in
            if let p = points.filter({ $0.series == title(t) }).min(by: {
              abs($0.x - x) < abs($1.x - x)
            }), abs(p.x - x) < 6 {
              Text(p.series + " · " + vm.format(metric, p.y))
            }
          }
        }
      }
      ForEach(selected) { t in
        Section(title(t)) {
          if let report = t.vehicleReport {
            NavigationLink(vm.l("reportTitle")) { VehicleReportView(vm: vm, archived: report) }
          }
          LabeledContent(vm.l("distance"), value: vm.format(.since, t.measuredDistance))
          LabeledContent(vm.l("runtime"), value: vm.format(.runtime, t.engine))
          LabeledContent(vm.l("driving"), value: vm.format(.runtime, t.driving))
          LabeledContent(vm.l("average"), value: vm.format(.average, t.average))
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
    }.task(id: metric.id + (second?.uuidString ?? "")) {
      points = []
      for t in selected {
        var group = 0
        for s in vm.samples(t.id) {
          guard !s.gap, let y = s.values[metric] else {
            group += 1
            continue
          }
          points.append(
            Point(
              x: s.time.timeIntervalSince(t.start), y: y, series: title(t),
              group: t.id.uuidString + String(group)))
        }
      }
    }
  }
  func title(_ trip: Trip) -> String {
    (trip.id == first.id ? "A · " : "B · ") + trip.start.formatted()
  }
}
