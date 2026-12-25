import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

private struct CapabilityFile: Transferable {
  let snapshot: ConnectionCheck
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { (file: CapabilityFile) in
      try file.snapshot.export()
    }.suggestedFileName("VolvoMonitor-OBD-check.json")
  }
}

struct ConnectionCheckView: View {
  @ObservedObject var vm: Monitor
  @Environment(\.scenePhase) private var phase

  var body: some View {
    List {
      Section("OBD-II · READ ONLY") {
        Label(
          vm.demo ? "DEMO" : vm.p.mode == .ble ? "Bluetooth LE" : "Wi-Fi",
          systemImage: "antenna.radiowaves.left.and.right"
        )
        .font(.headline)
        if vm.demo {
          Text(vm.l("checkDemo"))
        } else {
          Text(vm.l("checkIntro"))
          Text(vm.l("checkStationary")).font(.footnote).foregroundStyle(.secondary)
        }
        if vm.running {
          Label(vm.l("checkStopFirst"), systemImage: "pause.circle")
        } else if let problem = vm.configurationIssue {
          Label(vm.l(problem.rawValue), systemImage: "gearshape")
        }
        if vm.testing {
          Button(vm.l("cancelCheck")) { vm.cancelCheck() }
        } else {
          Button(vm.l(vm.check == nil ? "startCheck" : "repeatCheck")) { vm.startCheck() }
            .disabled(vm.running || vm.configurationIssue != nil)
        }
      }
      if let check = vm.check {
        Section(vm.l("checkSteps")) {
          ForEach(ConnectionCheck.Stage.allCases, id: \.self) { stage in
            stageRow(stage, check)
          }
          if let count = check.supportedCount {
            LabeledContent(vm.l("checkSupport"), value: "\(count) / \(Request.sensors.count)")
          }
        }
        if let result = check.result {
          Section {
            Text(vm.l(result.rawValue)).font(.headline)
            if let reason = check.reason { Text(vm.l(reason)) }
            if result == .checkFailed {
              Text(vm.l(hint(check))).font(.footnote)
            } else if result == .checkLimited {
              Text(vm.l("checkLimitNote")).font(.footnote)
            }
          }
        }
        if !check.outcomes.isEmpty {
          Section(vm.l("checkSamples")) {
            ForEach(ConnectionCheck.Signal.allCases, id: \.self) { field in
              VStack(alignment: .leading, spacing: 4) {
                LabeledContent(vm.l(field.rawValue), value: reading(field, check))
                Text(
                  VehicleReport.key(field.pid) + " · "
                    + vm.l(check.outcomes[field.rawValue]?.rawValue ?? "scanSkipped")
                )
                .font(.caption).foregroundStyle(.secondary)
              }
            }
          }
        }
        if let result = check.result, result != .checkCancelled {
          Section {
            ShareLink(
              item: CapabilityFile(snapshot: check), preview: SharePreview("Volvo Monitor · OBD-II")
            ) {
              Label(vm.l("checkShare"), systemImage: "square.and.arrow.up")
            }
            Text(vm.l("checkPrivacy")).font(.caption).foregroundStyle(.secondary)
          }
        }
      }
    }.navigationTitle(vm.l("connectionTest")).navigationBarTitleDisplayMode(.inline)
      .onDisappear { vm.cancelCheck() }
      .onChange(of: phase) { if phase == .background { vm.cancelCheck() } }
  }

  private func hint(_ check: ConnectionCheck) -> String {
    switch check.stage {
    case .checkLink: return check.mode == .ble ? "checkBLEHelp" : "checkWiFiHelp"
    case .checkELM: return "checkAdapterHelp"
    case .checkMap, .checkRPM, .checkDPF: return "checkVehicleHelp"
    }
  }

  @ViewBuilder private func stageRow(_ stage: ConnectionCheck.Stage, _ check: ConnectionCheck)
    -> some View
  {
    let stages = ConnectionCheck.Stage.allCases
    let current = stage == check.stage
    let past = stages.prefix(while: { $0 != check.stage }).contains(stage)
    HStack {
      Text(vm.l(stage.rawValue))
      Spacer()
      if current && check.result == nil {
        ProgressView()
      } else if current && check.result == .checkFailed {
        Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange).accessibilityLabel(
          vm.l("checkFailed"))
      } else if current && check.result == .checkLimited {
        Image(systemName: "minus.circle").foregroundStyle(.orange).accessibilityLabel(
          vm.l("partial"))
      } else if past || (current && check.result != .checkCancelled) {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).accessibilityLabel(
          vm.l("read"))
      } else {
        Text("—").foregroundStyle(.secondary)
      }
    }
  }

  private func reading(_ field: ConnectionCheck.Signal, _ check: ConnectionCheck) -> String {
    if field == .status, let active = check.regenerating {
      return vm.l(active ? "active" : "inactive")
    }
    guard let metric = Metric(rawValue: field.rawValue) else { return "—" }
    return vm.format(metric, check.values[metric])
  }
}
