import SwiftUI

struct Dashboard: View {
  @ObservedObject var vm: Monitor
  private let columns = [GridItem(.adaptive(minimum: 150), spacing: 14)]
  var body: some View {
    NavigationStack {
      ScrollView {
        VStack(alignment: .leading, spacing: 18) {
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
            Image(systemName: "aqi.medium").font(.title)
            Text("DPF").bold()
            Spacer()
            Text(vm.l(vm.status.rawValue))
              .foregroundStyle(vm.status == .active ? Color.orange : .secondary)
          }.padding().glassEffect(.regular, in: .rect(cornerRadius: 22))
          LazyVGrid(columns: columns, spacing: 14) {
            ForEach(vm.p.order) { m in
              let value = vm.values[m]
              let alarm = vm.p.alarm(m, value)
              VStack(alignment: .leading, spacing: 8) {
                Text(vm.l(m.rawValue)).font(.subheadline)
                if m == .speed || m == .rpm {
                  Gauge(
                    value: min(max(value ?? 0, 0), m == .rpm ? 6000 : 240),
                    in: 0...(m == .rpm ? 6000 : 240)
                  ) {
                    Image(systemName: "speedometer")
                  }.gaugeStyle(.accessoryCircularCapacity).tint(value == nil ? Color.gray : .teal)
                }
                Text(vm.format(m)).font(.title2.bold().monospacedDigit())
                  .lineLimit(1).minimumScaleFactor(0.55).contentTransition(.numericText())
                Text(
                  vm.l(
                    alarm
                      ? "warning"
                      : value == nil
                        ? "unavailable" : vm.demo ? "demo" : m.calculated ? "derived" : "ecu")
                )
                .font(.caption).foregroundStyle(alarm ? Color.red : .secondary)
              }.frame(maxWidth: .infinity, minHeight: 116, alignment: .leading)
                .padding().background(.background, in: RoundedRectangle(cornerRadius: 22))
            }
          }
        }.padding()
      }.background(Color(.systemGroupedBackground)).navigationTitle("Volvo Monitor")
    }
  }
}
