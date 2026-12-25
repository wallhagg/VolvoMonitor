import Charts
import SwiftUI

struct LiveMetricView: View {
  @ObservedObject var vm: Monitor
  let metric: Metric
  @State private var window = LiveHistory.Window.minute
  @State private var selection: Date?

  private var unit: String {
    metric.converted(1, imperial: vm.p.imperial)?.unit ?? metric.unit
  }

  private var source: String {
    if vm.demo { return vm.l("demo") }
    if metric.calculated { return vm.l("derived") }
    if let pid = Request.sensors.first(where: { OBD.metrics[$0]?.contains(metric) == true }) {
      return "ECU · " + VehicleReport.key(pid)
    }
    return vm.l("unavailable")
  }

  private var explanation: String? {
    if !vm.connected { return vm.l(vm.state) }
    if vm.values[metric] != nil { return nil }
    if vm.demo || metric.calculated { return vm.l("unavailable") }
    guard let pid = Request.sensors.first(where: { OBD.metrics[$0]?.contains(metric) == true })
    else { return vm.l("blocked") }
    guard let report = vm.trip?.vehicleReport else { return vm.l("unavailable") }
    let outcome = report.outcome(pid, metric: metric)
    return vm.l(outcome == .observedPID ? "stale" : outcome.rawValue)
  }

  var body: some View {
    let now = Date()
    let points = vm.trends.points(metric, window: window, now: now, imperial: vm.p.imperial)
    let alarm = vm.p.alarm(metric, vm.values[metric])
    List {
      Section {
        HStack {
          Text(vm.format(metric)).font(.largeTitle.bold().monospacedDigit())
            .foregroundStyle(alarm ? Color.red : Color.primary)
          Spacer()
          Text(source).font(.caption).foregroundStyle(.secondary)
        }
        if let explanation { Label(explanation, systemImage: "info.circle") }
        if let time = vm.trends.latest(metric), vm.values[metric] != nil {
          LabeledContent(vm.l("lastUpdate"), value: time.formatted(date: .omitted, time: .standard))
        }
        if let threshold = vm.p.threshold(metric) {
          LabeledContent(
            vm.l("userLimit"),
            value: (metric == .volts ? "< " : "> ") + vm.format(metric, threshold))
          if alarm {
            Label(vm.l("warning"), systemImage: "exclamationmark.triangle.fill").foregroundStyle(
              .red)
          }
        }
      }
      Section(vm.l("liveTrend")) {
        Picker(vm.l("period"), selection: $window) {
          Text("1 min").tag(LiveHistory.Window.minute)
          Text("5 min").tag(LiveHistory.Window.fiveMinutes)
        }.pickerStyle(.segmented).onChange(of: window) { selection = nil }
        if points.isEmpty {
          Text(vm.l("noTrend")).foregroundStyle(.secondary)
        } else {
          plot(points, now: now)
          if let selection,
            let nearest = points.min(by: {
              abs($0.time.timeIntervalSince(selection)) < abs($1.time.timeIntervalSince(selection))
            }), abs(nearest.time.timeIntervalSince(selection)) <= 5
          {
            LabeledContent(
              nearest.time.formatted(date: .omitted, time: .standard),
              value: metric.formatted(nearest.value, unit: unit))
          }
          if let minimum = points.map(\.value).min(), let maximum = points.map(\.value).max() {
            LabeledContent("Min", value: metric.formatted(minimum, unit: unit))
            LabeledContent("Max", value: metric.formatted(maximum, unit: unit))
          }
          LabeledContent(vm.l("samplesCount"), value: String(points.count))
          Text(vm.l("trendNote")).font(.footnote).foregroundStyle(.secondary)
        }
      }
    }.navigationTitle(vm.l(metric.rawValue)).navigationBarTitleDisplayMode(.inline)
      .onChange(of: vm.connected) { selection = nil }
  }

  private func plot(_ points: [LiveHistory.Point], now: Date) -> some View {
    Chart {
      ForEach(points) { point in
        LineMark(
          x: .value("Time", point.time), y: .value(unit, point.value),
          series: .value("Segment", point.segment)
        )
        .foregroundStyle(Color.teal)
        .symbol(.circle).symbolSize(points.count < 90 ? 14 : 3)
      }
      if let threshold = vm.p.threshold(metric),
        let converted = metric.converted(threshold, imperial: vm.p.imperial)
      {
        RuleMark(y: .value(unit, converted.value))
          .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4])).foregroundStyle(.orange)
      }
      if let selection { RuleMark(x: .value("Time", selection)).foregroundStyle(.secondary) }
    }
    .chartXScale(domain: now.addingTimeInterval(-Double(window.rawValue))...now)
    .chartYAxisLabel(unit)
    .chartXSelection(value: $selection)
    .frame(height: 230)
  }
}
