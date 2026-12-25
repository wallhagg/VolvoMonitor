import SwiftUI

struct Dashboard: View {
  @ObservedObject var vm: Monitor
  @Environment(\.dynamicTypeSize) private var textSize
  private var large: Bool { vm.p.largeTiles == true }
  private var columns: [GridItem] {
    if textSize.isAccessibilitySize { return [GridItem(.flexible())] }
    return [GridItem(.adaptive(minimum: large ? 244 : 145), spacing: 12)]
  }
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 14) {
          HStack {
            VStack(alignment: .leading, spacing: 6) {
              Label(vm.l(vm.state), systemImage: vm.connected ? "link" : "link.badge.plus")
                .foregroundStyle(vm.connected ? Color.green : .secondary)
              if let time = vm.last {
                Text(
                  (vm.connected ? "" : vm.l("stale") + " · ")
                    + time.formatted(date: .omitted, time: .standard)
                ).monospacedDigit().font(.caption)
              }
            }
            Spacer()
            Button(vm.l(vm.running ? "stop" : "connect")) { vm.toggle() }
              .buttonStyle(.glassProminent)
              .disabled(!vm.running && (vm.testing || vm.configurationIssue != nil))
          }
          if let service = vm.activeService {
            Text("BLE · " + GATT.title(service)).font(.caption.monospaced()).foregroundStyle(
              .secondary)
          }
          if let failure = vm.lastLinkFailure {
            LinkFailureView(vm: vm, failure: failure)
              .padding(12).background(.thinMaterial, in: RoundedRectangle(cornerRadius: 16))
          }
          if let issue = vm.configurationIssue {
            Label(vm.l(issue.rawValue), systemImage: "gearshape").font(.footnote)
          }
          if !vm.running {
            NavigationLink {
              ConnectionCheckView(vm: vm)
            } label: {
              Label(vm.l("connectionTest"), systemImage: "checklist").font(.subheadline)
            }
          }
          HStack {
            Label("DPF", systemImage: "aqi.medium").bold()
            if let start = vm.trip?.active?.start, vm.status == .active {
              Text(start, style: .timer).monospacedDigit()
            }
            Spacer()
            Text(vm.l(vm.status.rawValue))
              .foregroundStyle(vm.status == .active ? Color.orange : .secondary)
          }.padding().glassEffect(.regular, in: .rect(cornerRadius: 22))
          PagePicker(vm: vm)
          ForEach(Preferences.watchedMetrics.filter { vm.p.alarm($0, vm.values[$0]) }) { metric in
            NavigationLink {
              LiveMetricView(vm: vm, metric: metric)
            } label: {
              Label(
                vm.l("warning") + " · " + vm.l(metric.rawValue) + " · " + vm.format(metric),
                systemImage: "exclamationmark.triangle.fill"
              )
              .font(.subheadline.bold()).foregroundStyle(.red)
            }
          }
          if vm.p.tiles.isEmpty {
            NavigationLink(vm.l("addTiles")) { Tiles(vm: vm, widget: false) }
              .buttonStyle(.bordered)
          } else {
            LazyVGrid(columns: columns, spacing: 12) {
              ForEach(vm.p.displayedTiles) { metric in
                NavigationLink {
                  LiveMetricView(vm: vm, metric: metric)
                } label: {
                  MeterTile(vm: vm, metric: metric, large: large)
                }.buttonStyle(.plain)
              }
            }
          }
          if vm.connected, let trip = vm.trip {
            HStack {
              Label(vm.format(.since, trip.measuredDistance), systemImage: "road.lanes")
              Spacer()
              Label(vm.format(.average, trip.average), systemImage: "fuelpump")
            }.font(.footnote.monospacedDigit()).foregroundStyle(.secondary)
          }
        }.padding()
      }.background(Color(.systemGroupedBackground)).navigationTitle("Volvo Monitor")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .topBarLeading) {
            NavigationLink {
              Tiles(vm: vm, widget: false)
            } label: {
              Label(vm.l("tiles"), systemImage: "slider.horizontal.3")
            }
          }
          ToolbarItem(placement: .topBarTrailing) {
            Button {
              vm.p.largeTiles = !large
            } label: {
              Label(
                vm.l(large ? "allTiles" : "bigTiles"),
                systemImage: large ? "square.grid.2x2" : "arrow.up.left.and.arrow.down.right")
            }
          }
        }
    }
  }
}

struct PagePicker: View {
  @ObservedObject var vm: Monitor
  @Environment(\.dynamicTypeSize) private var textSize
  private var picker: some View {
    Picker(vm.l("dashboard"), selection: $vm.p.selectedPage) {
      ForEach(DashboardPage.allCases, id: \.self) { page in Text(vm.l(page.rawValue)).tag(page) }
    }
  }
  var body: some View {
    if textSize.isAccessibilitySize {
      picker.pickerStyle(.menu)
    } else {
      picker.pickerStyle(.segmented)
    }
  }
}

private struct MeterTile: View {
  @ObservedObject var vm: Monitor
  let metric: Metric
  let large: Bool
  var body: some View {
    let value = vm.values[metric]
    let alarm = vm.p.alarm(metric, value)
    let available = value.flatMap { metric.converted($0, imperial: vm.p.imperial) } != nil
    let tint: Color = alarm ? .red : available ? .teal : .secondary
    let source =
      alarm
      ? "warning"
      : !available ? "unavailable" : vm.demo ? "demo" : metric.calculated ? "derived" : "ecu"
    VStack(alignment: .leading, spacing: 9) {
      HStack(alignment: .top) {
        Text(vm.l(metric.rawValue)).font(.subheadline.weight(.medium))
        Spacer(minLength: 4)
        Image(systemName: alarm ? "exclamationmark.triangle.fill" : "chart.xyaxis.line")
          .font(.caption).foregroundStyle(tint).accessibilityHidden(true)
      }
      Spacer(minLength: 0)
      HStack {
        if let value, metric == .speed || metric == .rpm {
          let maximum = metric == .rpm ? 6000.0 : 240.0
          Gauge(value: min(max(value, 0), maximum), in: 0...maximum) {
            Image(systemName: "speedometer")
          }
          .gaugeStyle(.accessoryCircularCapacity).tint(tint).accessibilityHidden(true)
          .scaleEffect(large ? 1 : 0.75).frame(width: large ? 52 : 38)
        }
        Text(vm.format(metric)).font(
          large ? .largeTitle.bold().monospacedDigit() : .title2.bold().monospacedDigit()
        )
        .lineLimit(1).minimumScaleFactor(0.55).contentTransition(.numericText())
        .foregroundStyle(alarm ? Color.red : available ? Color.primary : Color.secondary)
      }
      HStack {
        Text(vm.l(source))
        Spacer(minLength: 2)
        if available, let time = vm.trends.latest(metric) {
          Text(time.formatted(date: .omitted, time: .standard)).monospacedDigit()
        }
      }.font(.caption).foregroundStyle(alarm ? Color.red : Color.secondary)
    }
    .frame(maxWidth: .infinity, minHeight: large ? 120 : 112, alignment: .leading)
    .padding(14).background(.background, in: RoundedRectangle(cornerRadius: 22))
    .accessibilityElement(children: .combine).accessibilityHint(vm.l("showTrend"))
  }
}
