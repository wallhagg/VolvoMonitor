import Charts
import CoreTransferable
import SwiftUI
import UniformTypeIdentifiers

private struct TripCSVFile: Transferable {
  let report: TripReport
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .commaSeparatedText) { (file: TripCSVFile) in
      try file.report.export(csv: true)
    }.suggestedFileName("VolvoMonitor-trips.csv")
  }
}
private struct TripJSONFile: Transferable {
  let report: TripReport
  static var transferRepresentation: some TransferRepresentation {
    DataRepresentation(exportedContentType: .json) { (file: TripJSONFile) in
      try file.report.export(csv: false)
    }.suggestedFileName("VolvoMonitor-trips.json")
  }
}

private func elapsed(_ seconds: Double?) -> String {
  guard let seconds else { return "—" }
  return Duration.seconds(seconds.rounded()).formatted(.time(pattern: .hourMinuteSecond))
}

struct FuelRows: View {
  let vm: Monitor
  let totals: TripTotals

  var body: some View {
    LabeledContent(vm.l("average"), value: vm.format(.average, totals.litersPer100Km))
    LabeledContent(
      vm.l("fuelVolume"), value: TripAnalysis.volume(totals.fuelLiters, imperial: vm.p.imperial))
    LabeledContent(vm.l("fuelDistance"), value: vm.format(.since, totals.fuelDistanceKm))
    if let percent = totals.fuelDistancePercent {
      VStack(alignment: .leading, spacing: 6) {
        LabeledContent(vm.l("fuelCoverage"), value: String(format: "%.1f%%", percent))
        ProgressView(value: percent, total: 100).accessibilityHidden(true)
      }
    }
    LabeledContent(vm.l("runningStop"), value: elapsed(totals.stationarySeconds))
    if let seconds = totals.stationarySeconds, seconds > 0 {
      LabeledContent(vm.l("measuredStop"), value: elapsed(totals.stationaryFuelSeconds))
      LabeledContent(
        vm.l("stopFuel"),
        value: TripAnalysis.volume(totals.stationaryLiters, imperial: vm.p.imperial))
    }
    if totals.sessionsWithIdleData < totals.sessions {
      Text(vm.l("stopNote") + " \(totals.sessionsWithIdleData)/\(totals.sessions)")
        .font(.footnote).foregroundStyle(.secondary)
    }
  }
}

private struct PriceEstimate: View {
  let vm: Monitor
  let totals: TripTotals
  @State private var price = ""
  @FocusState private var editing: Bool
  var body: some View {
    Section(vm.l("costEstimate")) {
      HStack {
        Text(vm.l("literPrice"))
        TextField("PLN/l", text: $price)
          .multilineTextAlignment(.trailing).keyboardType(.decimalPad).focused($editing)
          .accessibilityLabel(vm.l("literPrice"))
        if !price.isEmpty {
          Button {
            price = ""
            editing = false
          } label: {
            Image(systemName: "xmark.circle.fill")
          }
          .buttonStyle(.borderless).accessibilityLabel(vm.l("clearPrice"))
        }
      }
      if let amount = totals.cost(pricePerLiter: price) {
        LabeledContent(vm.l("estimatedCost"), value: String(format: "%.2f PLN", amount))
      } else if !price.isEmpty {
        Text(vm.l("invalidPrice")).foregroundStyle(.secondary)
      }
      Text(vm.l("costNote")).font(.footnote).foregroundStyle(.secondary)
    }
  }
}

private struct TripBars: View {
  let vm: Monitor
  let analysis: TripAnalysis
  @State private var chart = Series.distance
  @State private var selected: Date?
  enum Series: String, CaseIterable { case distance, average, fuelVolume }

  private func point(_ totals: TripTotals) -> (value: Double, unit: String)? {
    switch chart {
    case .distance:
      return totals.distanceKm.flatMap { Metric.since.converted($0, imperial: vm.p.imperial) }
    case .average:
      return totals.litersPer100Km.flatMap { Metric.average.converted($0, imperial: vm.p.imperial) }
    case .fuelVolume:
      guard let liters = totals.fuelLiters else { return nil }
      return vm.p.imperial ? (liters / 3.78541, "US gal") : (liters, "l")
    }
  }

  private func description(_ date: Date) -> String {
    switch analysis.grouping {
    case .year: return date.formatted(.dateTime.year())
    case .month: return date.formatted(.dateTime.month(.wide).year())
    default: return date.formatted(date: .abbreviated, time: .omitted)
    }
  }

  var body: some View {
    let buckets = analysis.buckets.filter { point($0.totals) != nil }
    Section {
      Picker(vm.l("metric"), selection: $chart) {
        ForEach(Series.allCases, id: \.self) { Text(vm.l($0.rawValue)).tag($0) }
      }.onChange(of: chart) { selected = nil }
      if let last = buckets.last, let unit = point(last.totals)?.unit {
        VStack(alignment: .leading, spacing: 10) {
          let current = selected.flatMap { date in
            buckets.first {
              Calendar.current.isDate(date, equalTo: $0.start, toGranularity: analysis.grouping)
            }
          }
          let date = selected ?? last.start
          let total = selected == nil ? last.totals : current?.totals
          LabeledContent(description(date)) {
            if let total, let p = point(total) {
              Text(String(format: chart == .fuelVolume ? "%.3f %@" : "%.1f %@", p.value, p.unit))
                .bold().monospacedDigit()
            } else {
              Text("—")
            }
          }
          Chart(buckets) { bucket in
            if let p = point(bucket.totals) {
              BarMark(
                x: .value(vm.l("period"), bucket.start, unit: analysis.grouping),
                y: .value(unit, p.value)
              )
              .foregroundStyle(current?.id == bucket.id ? Color.orange : Color.accentColor)
              .accessibilityLabel(Text(description(bucket.start)))
              .accessibilityValue(Text(String(format: "%.3f %@", p.value, p.unit)))
            }
          }.frame(height: 180).chartXSelection(value: $selected)
          Text(vm.l("chartNote")).font(.caption).foregroundStyle(.secondary)
        }
      } else {
        Text(vm.l("noTripValues")).foregroundStyle(.secondary)
      }
    }
  }
}

struct TripReportView: View {
  let vm: Monitor
  @State private var history = [Trip]()
  @State private var period = CycleAnalysis.Period.month
  @State private var anchor = Date()
  @State private var filter = TripAnalysis.Filter.all

  var body: some View {
    let analysis = TripAnalysis(
      history, demo: vm.demo, period: period, anchor: anchor, filter: filter)
    let t = analysis.totals
    List {
      Section {
        if vm.demo { Label(vm.l("demo"), systemImage: "play.circle") }
        Picker(vm.l("period"), selection: $period) {
          ForEach(CycleAnalysis.Period.allCases, id: \.self) { Text(vm.l($0.rawValue)).tag($0) }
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
        Picker(vm.l("tripFilter"), selection: $filter) {
          ForEach(TripAnalysis.Filter.allCases, id: \.self) { Text(vm.l($0.rawValue)).tag($0) }
        }
        Text(vm.l("rangeNote")).font(.footnote).foregroundStyle(.secondary)
      }
      if t.sessions == 0 {
        Label(vm.l("noTrips"), systemImage: "calendar")
      } else {
        Section(vm.l("statistics")) {
          LabeledContent(vm.l("closedTrips"), value: String(t.sessions))
          LabeledContent(vm.l("distance"), value: vm.format(.since, t.distanceKm))
          LabeledContent(vm.l("meanSpeed"), value: vm.format(.speed, t.averageKmh))
          LabeledContent(vm.l("runtime"), value: elapsed(t.engineSeconds))
          LabeledContent(vm.l("driving"), value: elapsed(t.drivingSeconds))
          LabeledContent(vm.l("gap"), value: String(t.gaps))
          LabeledContent("DPF · " + vm.l("finished"), value: String(t.finishedCycles))
          LabeledContent("DPF · " + vm.l("interrupted"), value: String(t.interruptedCycles))
          LabeledContent(vm.l("withDTC"), value: String(t.sessionsWithCodes))
        }
        TripBars(vm: vm, analysis: analysis)
        Section(vm.l("fuelPage")) {
          LabeledContent(vm.l("withFuel"), value: "\(t.sessionsWithFuel)/\(t.sessions)")
          FuelRows(vm: vm, totals: t)
          Text(vm.l("coverageNote")).font(.footnote).foregroundStyle(.secondary)
        }
        if t.fuelLiters != nil { PriceEstimate(vm: vm, totals: t) }
        share(TripReport(analysis))
        Section(vm.l("closedTrips")) {
          ForEach(analysis.trips) { trip in
            NavigationLink {
              Comparison(vm: vm, first: trip)
            } label: {
              VStack(alignment: .leading) {
                Text(trip.start.formatted()).bold()
                Text(
                  vm.format(.since, trip.measuredDistance) + " · "
                    + vm.format(.average, trip.average)
                )
                .font(.subheadline)
              }
            }
          }
        }
      }
    }.navigationTitle(vm.l("journeyReport")).navigationBarTitleDisplayMode(.inline)
      .scrollDismissesKeyboard(.immediately)
      .onReceive(vm.$history) { trips in
        // Saving another sample in an open session cannot change this report.
        if history.isEmpty || trips.first?.closed != false { history = trips }
      }
  }

  private func share(_ report: TripReport) -> some View {
    Section(vm.l("exportSelection")) {
      HStack {
        ShareLink(item: TripCSVFile(report: report), preview: SharePreview("Volvo Monitor · CSV")) {
          Label("CSV", systemImage: "square.and.arrow.up")
        }
        ShareLink(item: TripJSONFile(report: report), preview: SharePreview("Volvo Monitor · JSON"))
        {
          Label("JSON", systemImage: "square.and.arrow.up")
        }
      }.buttonStyle(.bordered)
      Text(vm.l("tripPrivacy")).font(.footnote).foregroundStyle(.secondary)
    }
  }
}
