import SwiftUI

@main struct VolvoMonitor: App {
  @StateObject private var vm = Monitor()
  @Environment(\.scenePhase) private var phase
  var body: some Scene {
    WindowGroup {
      VStack(spacing: 0) {
        if vm.demo {
          Text("DEMO · " + vm.l("simulation")).font(.caption.bold()).frame(maxWidth: .infinity)
            .padding(.vertical, 5).background(Color.orange.opacity(0.18))
        }
        TabView {
          Tab(vm.l("dashboard"), systemImage: "gauge.with.dots.needle.67percent") {
            Dashboard(vm: vm).id(vm.demo)
          }
          Tab("DPF", systemImage: "aqi.medium") { DPFView(vm: vm).id(vm.demo) }
          Tab(vm.l("history"), systemImage: "chart.xyaxis.line") { HistoryView(vm: vm).id(vm.demo) }
          Tab(vm.l("diagnostics"), systemImage: "stethoscope") { Diagnostics(vm: vm).id(vm.demo) }
          Tab(vm.l("settings"), systemImage: "gearshape") { SettingsView(vm: vm) }
        }
      }.tint(.teal).environment(\.locale, Locale(identifier: vm.p.language))
        #if targetEnvironment(simulator)
          .task {
            if ProcessInfo.processInfo.arguments.contains("-MonitorDemoSmoke"),
              vm.demo, !vm.running, vm.history.isEmpty
            {
              await vm.verifyDemoCheck()
              vm.toggle()
            }
          }
        #endif
        .onChange(of: phase) { if phase == .active { vm.checkGap() } }
        .alert(vm.l("storageError"), isPresented: $vm.problem) { Button("OK") {} }
    }
  }
}
struct Diagnostics: View {
  @ObservedObject var vm: Monitor
  var body: some View {
    NavigationStack {
      List {
        if let issue = vm.lastMonitoringIssue {
          MonitoringIssueSection(vm: vm, issue: issue)
        }
        Section {
          NavigationLink {
            VehicleReportView(vm: vm)
          } label: {
            Label(vm.l("reportTitle"), systemImage: "doc.text.magnifyingglass")
          }
          Label(vm.l("unconfirmed"), systemImage: "questionmark.circle").font(.footnote)
        }
        Section(vm.l("turbo")) {
          ForEach([Metric.boostTarget, .boostActual, .boostDeviation, .boost]) { m in
            LabeledContent(vm.l(m.rawValue), value: vm.format(m))
          }
          Text(vm.demo ? "DEMO" : vm.l("boostNote")).font(.footnote)
        }
        Section("OBD-II · READ ONLY") {
          NavigationLink {
            ScanHistoryView(vm: vm)
          } label: {
            Label(vm.l("dtcHistory"), systemImage: "clock.arrow.circlepath")
          }
          Button(vm.l("scanDTC")) { vm.scanPending = true }
            .disabled(
              vm.demo || !vm.connected || vm.trip == nil || vm.scanPending
                || vm.scanResult == "scanning")
          if vm.scanResult == "scanning" || vm.scanPending {
            ProgressView(vm.l("scanning"))
          } else if let last = vm.trip?.scans?.last, vm.connected {
            Text(
              vm.l("lastScan") + " · " + last.updated.formatted(date: .abbreviated, time: .standard)
            ).font(.caption)
            ScanSummary(vm: vm, scan: last)
          }
          if let trip = vm.history.first, !trip.faults.isEmpty {
            Text(vm.l("recorded") + " · " + trip.start.formatted()).font(.caption)
            ForEach(trip.faults) { fault in FaultRow(vm: vm, fault: fault) }
          }
        }
        Section(vm.l("measurements")) {
          ForEach(
            Metric.allCases.filter {
              ![Metric.boostTarget, .boostActual, .boostDeviation, .boost].contains($0)
            }
          ) { m in
            VStack(alignment: .leading) {
              LabeledContent(vm.l(m.rawValue), value: vm.format(m))
              if vm.demo {
                Text("DEMO").font(.caption)
              } else if m.calculated {
                Text(vm.l("derived")).font(.caption)
              } else if let id = Request.sensors.first(where: {
                OBD.metrics[$0]?.contains(m) == true
              }) {
                Text(
                  String(format: "01 %02X · ", id)
                    + vm.l(vm.reported.contains(id) ? "supported" : "unavailable")
                ).font(.caption)
              }
            }
          }
        }
      }.navigationTitle(vm.l("diagnostics"))
    }
  }
}
struct SettingsView: View {
  @ObservedObject var vm: Monitor
  var body: some View {
    NavigationStack {
      Form {
        Section("Volvo V40 II · D4 · 2012") {
          Picker(vm.l("source"), selection: $vm.p.mode) {
            Text("DEMO").tag(Mode.demo)
            Text("BLE").tag(Mode.ble)
            Text("Wi-Fi").tag(Mode.wifi)
          }.pickerStyle(.segmented)
          if !vm.demo { adapter }
        }.disabled(vm.running || vm.testing)
        Section {
          NavigationLink {
            ConnectionCheckView(vm: vm)
          } label: {
            Label(vm.l("connectionTest"), systemImage: "checklist")
          }
          if let issue = vm.configurationIssue {
            Label(vm.l(issue.rawValue), systemImage: "exclamationmark.triangle").font(.footnote)
          }
        }
        Section(vm.l("dashboard")) {
          NavigationLink(vm.l("tiles")) { Tiles(vm: vm, widget: false) }
          NavigationLink("CarPlay · ★") { Tiles(vm: vm, widget: true) }
          Toggle("Live Activity · DPF", isOn: $vm.p.live)
          if Snapshot.shared == nil { Text(vm.l("groupMissing")).font(.caption) }
          Picker(vm.l("language"), selection: $vm.p.language) {
            Text("Polski").tag("pl")
            Text("English").tag("en")
          }
          Toggle("°F · mph · psi · mpg US", isOn: $vm.p.imperial)
          Picker(vm.l("retention"), selection: $vm.p.days) {
            ForEach([1, 7, 30, 90], id: \.self) { d in Text("\(d)").tag(d) }
          }.disabled(vm.running)
        }
        Section(vm.l("alerts")) {
          NotificationAccessView(vm: vm)
          Toggle(vm.l("voice"), isOn: $vm.p.speak)
          ForEach(Alert.allCases, id: \.self) { event in
            Toggle(
              vm.l(event.rawValue),
              isOn: Binding(
                get: { vm.p.alerts.contains(event) },
                set: { on in
                  if on { vm.p.alerts.insert(event) } else { vm.p.alerts.remove(event) }
                }))
          }
          Stepper(
            vm.l("coolant") + " > " + vm.format(.coolant, vm.p.coolant), value: $vm.p.coolant,
            in: 80...130)
          Stepper(vm.l("oil") + " > " + vm.format(.oil, vm.p.oil), value: $vm.p.oil, in: 80...160)
          Stepper(
            vm.l("volts") + " < " + vm.format(.volts, vm.p.volts), value: $vm.p.volts, in: 9...15,
            step: 0.1)
          Text(vm.l("thresholds")).font(.caption)
        }
        Section(vm.l("periods")) {
          Text(vm.l("rateNote")).font(.caption)
          ForEach(Request.sensors.filter { $0 != 12 }, id: \.self) { id in
            if let m = OBD.metrics[id]?.first {
              Picker(
                vm.l(m.rawValue),
                selection: Binding(
                  get: { vm.p.periods[m] ?? (id == 13 ? 2 : 5) }, set: { vm.p.periods[m] = $0 })
              ) {
                ForEach([1, 2, 5, 10], id: \.self) { i in Text("\(i) s").tag(i) }
              }
            }
          }
        }
      }.navigationTitle(vm.l("settings")).onDisappear { vm.endDiscovery() }
    }
  }
  @ViewBuilder private var adapter: some View {
    if vm.discovering {
      HStack {
        ProgressView()
        Button(vm.l("stopSearch")) { vm.endDiscovery() }
      }
    } else {
      Button(vm.l("search")) { vm.discover() }
    }
    if let message = vm.discoveryMessage { Text(vm.l(message)).font(.footnote) }
    if vm.p.mode == .ble {
      Picker("GATT", selection: $vm.p.gattSelection) {
        Text(vm.l("autoGATT")).tag(-1)
        ForEach(GATT.profiles.indices, id: \.self) { i in
          Text(GATT.title(GATT.profiles[i].service)).tag(i)
        }
      }
      Text(vm.l("autoGATTNote")).font(.footnote).foregroundStyle(.secondary)
      Text(vm.p.name.isEmpty ? vm.l("select") : vm.p.name)
      ForEach(Array(vm.devices.keys), id: \.self) { id in
        Button((vm.devices[id] ?? "") + " · " + id.uuidString.suffix(6)) {
          vm.p.bluetooth = id
          vm.p.name = vm.devices[id] ?? ""
          vm.endDiscovery()
        }
      }
    } else {
      ForEach(vm.services, id: \.self) { address in
        Button(address.debugDescription) {
          vm.endpoint = address
          vm.endDiscovery()
        }
      }
      if let endpoint = vm.endpoint {
        Text(endpoint.debugDescription)
        Button("IPv4") { vm.endpoint = nil }
      } else {
        TextField("IPv4", text: $vm.p.host).keyboardType(.numbersAndPunctuation)
        TextField(
          "TCP",
          text: Binding(
            get: { vm.p.port == 0 ? "" : String(vm.p.port) },
            set: { text in vm.p.port = Int(text) ?? 0 }
          )
        ).keyboardType(.numberPad)
      }
    }
    Text(vm.l("trusted")).font(.caption)
  }
}
struct Tiles: View {
  @ObservedObject var vm: Monitor
  let widget: Bool
  @State private var confirmReset = false
  private var items: [Metric] {
    get { widget ? vm.p.widget : vm.p.tiles }
    nonmutating set { if widget { vm.p.widget = newValue } else { vm.p.tiles = newValue } }
  }
  var body: some View {
    List {
      if !widget {
        Section {
          PagePicker(vm: vm)
          Toggle(
            vm.l("bigTiles"),
            isOn: Binding(get: { vm.p.largeTiles == true }, set: { vm.p.largeTiles = $0 }))
          Text(vm.l("layoutNote")).font(.footnote).foregroundStyle(.secondary)
          Button(vm.l("restorePage")) { confirmReset = true }
            .confirmationDialog(
              vm.l("resetPageQuestion"), isPresented: $confirmReset, titleVisibility: .visible
            ) {
              Button(vm.l("restorePage"), role: .destructive) { vm.p.resetPage() }
            }
        }
      }
      Section(vm.l("visible")) {
        ForEach(items) { m in Text(vm.l(m.rawValue)) }
          .onDelete { items.remove(atOffsets: $0) }
          .onMove { items.move(fromOffsets: $0, toOffset: $1) }
      }
      Section(vm.l("hidden")) {
        ForEach(Metric.allCases.filter { !items.contains($0) }) { m in
          Button(vm.l(m.rawValue)) { items.append(m) }.disabled(widget && items.count >= 3)
        }
      }
    }.navigationTitle(widget ? "CarPlay · ★" : vm.l("tiles")).toolbar { EditButton() }
  }
}
