import ActivityKit
import SwiftUI
import WidgetKit

private struct Entry: TimelineEntry {
  var date: Date
  var snapshot: Snapshot?
}
private struct Provider: TimelineProvider {
  func placeholder(in context: Context) -> Entry { Entry(date: Date(), snapshot: nil) }
  func read() -> Entry {
    let value = Snapshot.shared?.data(forKey: "snapshot").flatMap {
      try? JSONDecoder().decode(Snapshot.self, from: $0)
    }
    return Entry(date: Date(), snapshot: value)
  }
  func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
    completion(read())
  }
  func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
    let current = read()
    var entries = [current]
    if let s = current.snapshot, s.expiry > current.date {
      entries.append(Entry(date: s.expiry, snapshot: s))
    }
    completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(900))))
  }
}
private struct Panel: View {
  let s: Snapshot
  let kind: String
  let stale: Bool
  var body: some View {
    let p = s.preferences
    let fields: [Metric] =
      kind == "DPF"
      ? [.soot, .since, .inlet] : kind == "engine" ? [.coolant, .oil, .volts] : s.custom
    VStack(alignment: .leading, spacing: 4) {
      HStack {
        Text(s.demo ? "DEMO" : kind == "DPF" ? "DPF" : "V40").bold()
        Spacer()
        Text(s.time, style: .time).monospacedDigit()
      }.font(.caption)
      if stale || s.values.isEmpty {
        Label(p.label("stale"), systemImage: "clock").foregroundStyle(.secondary)
      } else {
        if kind == "DPF" {
          Text(p.label(s.status.rawValue)).bold().foregroundStyle(
            s.status == .active ? Color.orange : .primary)
        }
        ForEach(fields) { m in
          HStack {
            Text(p.label(m.rawValue)).foregroundStyle(.secondary)
            Spacer()
            Text(m.display(s.values[m], imperial: p.imperial)).bold().monospacedDigit()
          }.font(.caption).lineLimit(1).minimumScaleFactor(0.65)
        }
      }
    }
  }
}
@MainActor private func tile(kind: String, name: String) -> some WidgetConfiguration {
  StaticConfiguration(kind: kind, provider: Provider()) { entry in
    Group {
      if let s = entry.snapshot {
        Panel(s: s, kind: kind, stale: entry.date >= s.expiry)
      } else {
        Text("Volvo Monitor · —")
      }
    }.containerBackground(.fill.tertiary, for: .widget)
  }.configurationDisplayName(Text(name)).supportedFamilies([.systemSmall])
}
private struct DPFWidget: Widget {
  var body: some WidgetConfiguration { tile(kind: "DPF", name: "V40 · DPF") }
}
private struct EngineWidget: Widget {
  var body: some WidgetConfiguration { tile(kind: "engine", name: "V40 · °C / V") }
}
private struct CustomWidget: Widget {
  var body: some WidgetConfiguration { tile(kind: "custom", name: "V40 · ★") }
}
private struct LivePanel: View {
  @Environment(\.activityFamily) private var family
  let context: ActivityViewContext<Regeneration>
  var body: some View {
    let c = context
    if family == .small {
      VStack {
        Text(c.state.demo ? "DEMO · DPF" : "DPF").bold()
        if c.isStale {
          Text(c.state.preferences.label("stale"))
        } else {
          Text(c.attributes.started, style: .timer).monospacedDigit()
          Text(Metric.inlet.display(c.state.values[.inlet], imperial: c.state.imperial))
        }
      }
    } else {
      HStack {
        Panel(s: c.state, kind: "DPF", stale: c.isStale)
        if !c.isStale { Text(c.attributes.started, style: .timer).font(.title2.monospacedDigit()) }
      }.padding()
    }
  }
}
private struct BurnActivity: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: Regeneration.self) { c in
      LivePanel(context: c)
    } dynamicIsland: { c in
      DynamicIsland {
        DynamicIslandExpandedRegion(.leading) { Text(c.state.demo ? "DEMO · DPF" : "DPF") }
        DynamicIslandExpandedRegion(.trailing) {
          if !c.isStale { Text(c.attributes.started, style: .timer) }
        }
        DynamicIslandExpandedRegion(.bottom) { Panel(s: c.state, kind: "DPF", stale: c.isStale) }
      } compactLeading: {
        Text(c.state.demo ? "DEMO" : "DPF")
      } compactTrailing: {
        if c.isStale {
          Text("—")
        } else {
          Text(c.attributes.started, style: .timer).frame(width: 56)
        }
      } minimal: {
        Text(c.isStale ? "—" : c.state.demo ? "D" : "DPF")
      }
    }.supplementalActivityFamilies([.small])
  }
}
@main struct MonitorWidgets: WidgetBundle {
  var body: some Widget {
    DPFWidget()
    EngineWidget()
    CustomWidget()
    BurnActivity()
  }
}
