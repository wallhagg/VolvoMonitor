import Combine
import Foundation
import Network

@MainActor final class Monitor: ObservableObject {
  @Published var p: Preferences {
    didSet {
      UserDefaults.standard.set(try? JSONEncoder().encode(p), forKey: "settings")
      if oldValue.mode != p.mode {
        stop()
        endpoint = nil
        load()
      } else if oldValue.days != p.days && !running {
        load()
      }
      if oldValue.live != p.live || oldValue.language != p.language || oldValue.widget != p.widget
        || oldValue.imperial != p.imperial
      {
        publish(true)
      }
    }
  }
  @Published var state = "idle"
  @Published var running = false
  @Published var connected = false
  @Published var last: Date?
  @Published var status = Regen.unknown
  @Published var values = Values()
  @Published var history = [Trip]()
  @Published var trip: Trip?
  @Published var devices = [UUID: String]()
  @Published var services = [NWEndpoint]()
  @Published var endpoint: NWEndpoint?
  @Published var problem = false
  @Published var lastScan: Date?
  @Published var scanCodes = [Fault]()
  @Published var calibrationPending = false
  @Published var scanPending = false
  @Published var scanResult = "idle"
  @Published var reported = Set<Int>()
  private let delivery = Delivery()
  private var store: Store?
  private var worker: Task<Void, Never>?
  private var watcher: Task<Void, Never>?
  private var scanner: Transport?
  private var link: Transport?
  private var readings = [Metric: Reading]()
  private var lastFlag: Date?
  private var lastSaved = Date.distantPast
  private var alarms = Set<Alert>()
  private var known = Set<String>()
  private var generation = UUID()
  private var lastInput: Date?
  private var resumeAfterGap = false
  var demo: Bool { p.mode == .demo }
  func l(_ key: String) -> String { p.label(key) }
  func format(_ m: Metric) -> String { format(m, values[m]) }
  func format(_ m: Metric, _ v: Double?) -> String { m.display(v, imperial: p.imperial) }

  init() {
    p =
      UserDefaults.standard.data(forKey: "settings").flatMap {
        try? JSONDecoder().decode(Preferences.self, from: $0)
      } ?? Preferences()
    load()
    publish(true)
  }
  private func load() {
    history = []
    store = nil
    do {
      let storage = try Store(demo: demo)
      history = try storage.load(days: p.days)
      known = Set(history.flatMap(\.faults).map(\.id))
      store = storage
    } catch { problem = true }
  }
  func samples(_ key: UUID, from start: Date, through end: Date) async -> [Sample] {
    do {
      return try await store?.samples(key, from: start, through: end) ?? []
    } catch is CancellationError { return [] } catch {
      problem = true
      return []
    }
  }
  func export(csv: Bool) async -> URL? {
    guard let store else {
      problem = true
      return nil
    }
    do {
      let name = (demo ? "DEMO" : "V40") + "-" + UUID().uuidString + (csv ? ".csv" : ".json")
      let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
      try await store.export(trips: history, csv: csv, to: url)
      try Task.checkCancellation()
      return url
    } catch is CancellationError { return nil } catch {
      problem = true
      return nil
    }
  }
  func discover() {
    endDiscovery()
    devices = [:]
    services = []
    let s = Transport()
    scanner = s
    s.onDevice = { [weak self] id, name in self?.devices[id] = name }
    s.onService = { [weak self] list in self?.services = list }
    if p.mode == .ble { s.scan() } else { s.browse() }
    Task { [weak self, weak s] in
      try? await Task.sleep(for: .seconds(20))
      if self?.scanner === s { self?.endDiscovery() }
    }
  }
  func endDiscovery() {
    scanner?.close()
    scanner = nil
  }
  func toggle() {
    if running {
      stop()
      return
    }
    guard store != nil else {
      problem = true
      return
    }
    endDiscovery()
    running = true
    state = "connecting"
    let token = UUID()
    generation = token
    watcher = Task {
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        guard generation == token else { return }
        checkGap()
        refresh(Date())
      }
    }
    worker = Task {
      if demo { await simulate(token) } else { await monitor(token) }
      if generation == token { stop() }
    }
  }
  func stop() {
    generation = UUID()
    worker?.cancel()
    watcher?.cancel()
    worker = nil
    watcher = nil
    endDiscovery()
    link?.close()
    link = nil
    finish()
    running = false
    last = nil
    state = "idle"
    reported = []
    scanPending = false
    scanResult = "idle"
  }
  private func finish() {
    calibrationPending = false
    if let t = trip {
      if t.active != nil { trip?.detect(nil, at: t.last, values: [:]) }
      trip?.closed = true
      save()
    }
    lastScan = nil
    scanCodes = []
    trip = nil
    connected = false
    lastInput = nil
    resumeAfterGap = false
    lastFlag = nil
    readings = [:]
    values = [:]
    alarms = []
    status = .unknown
    publish(true)
  }
  private func save(_ sample: Sample? = nil) {
    guard let t = trip else { return }
    if history.first?.id == t.id { history[0] = t } else { history.insert(t, at: 0) }
    do { try store?.save(t, sample: sample) } catch { problem = true }
    lastSaved = Date()
  }
  private func gap() {
    if var t = trip {
      t.detect(nil, at: t.last, values: [:])
      t.gaps += 1
      resumeAfterGap = true
      trip = t
      save(Sample(time: Date(), values: [:], gap: true))
    }
    lastInput = nil
    lastFlag = nil
    connected = false
    readings = [:]
    values = [:]
    status = .unknown
    state = "stale"
    publish(true)
  }
  func checkGap() {
    if let time = lastInput, Date().timeIntervalSince(time) > 15 {
      gap()
      link?.close()
    }
  }
  private func publish(_ force: Bool = false) {
    delivery.publish(
      Snapshot(time: Date(), status: status, values: values, p: p, start: trip?.active?.start),
      enabled: p.live, force: force)
  }
  private func refresh(_ now: Date) {
    var v = readings.compactMapValues { $0.current(now) }
    if let a = v[.map], let b = v[.barometer] { v[.boost] = (a - b) / 100 }
    if let rate = v[.rate], let speed = v[.speed], speed > 1 {
      v[.consumption] = rate * 100 / speed
    }
    if !v.isEmpty { v[.average] = trip?.average }
    values = v
    if !demo, let current = v[.odometer] {
      let lastBurn = history.lazy.compactMap { $0.burns.last(where: { $0.result == .finished }) }
        .first
      values[.since] = lastBurn?.distanceSince(at: current)
    }
    if let lastFlag, now.timeIntervalSince(lastFlag) > 15 {
      let end = trip?.last ?? lastFlag
      trip?.detect(nil, at: end, values: [:])
      self.lastFlag = nil
      status = .unknown
      save()
      publish(true)
    }
  }
  private func ingest(
    _ input: Values, flag: Bool? = nil, isStatus: Bool = false, off: Bool = false, pid: Int? = nil,
    bytes: [UInt8] = []
  ) {
    checkGap()
    let now = Date()
    lastInput = now
    connected = true
    last = now
    state = "connected"
    for (m, x) in input { readings[m] = Reading(value: x, time: now) }
    refresh(now)
    if trip == nil && (input[.rpm] ?? 0) > 0 {
      trip = Trip(start: now, demo: demo)
      lastSaved = .distantPast
      if !demo {
        trip?.vehicleReport = VehicleReport(started: now, transport: p.mode, supported: reported)
        scanPending = true
      }
    }
    if let pid {
      trip?.vehicleReport?.record(pid, bytes: bytes, fields: input, flag: flag, at: now)
    }
    if var t = trip {
      // Gap markers exclude time without telemetry from all aggregates.
      if resumeAfterGap {
        t.last = now
        resumeAfterGap = false
      }
      t.record(now, values)
      trip = t
    }
    let old = status
    if isStatus || off {
      lastFlag = now
      let type =
        demo ? (flag == true ? true : nil) : trip?.vehicleReport?.observation(139)?.activeType
      status =
        trip?.detect(flag, at: now, values: values, engineOff: off, activeType: type) ?? .unknown
      if status != old {
        switch status {
        case .active: delivery.notify(.startDPF, p: p)
        case .finished: delivery.notify(.endDPF, p: p)
        case .interrupted: delivery.notify(.interruptedDPF, p: p)
        default: break
        }
      }
    }
    let checks: [Metric: Alert] = [.oil: .hotOil, .coolant: .hotCoolant, .volts: .lowBattery]
    for (metric, event) in checks where input[metric] != nil {
      if p.alarm(metric, input[metric]) {
        if alarms.insert(event).inserted { delivery.notify(event, p: p) }
      } else {
        alarms.remove(event)
      }
    }
    if now.timeIntervalSince(lastSaved) >= 5 || old != status {
      save(Sample(time: now, values: values))
    }
    publish()
  }
  private func fault(_ code: String, _ category: String) {
    let f = Fault(category: category, code: code, time: Date())
    if !scanCodes.contains(where: { $0.id == f.id }) { scanCodes.append(f) }
    guard trip != nil, trip?.faults.contains(where: { $0.id == f.id }) == false else { return }
    trip?.faults.append(f)
    if known.insert(f.id).inserted { delivery.notify(.newFault, p: p) }
    save()
  }
  private func simulate(_ token: UUID) async {
    for tick in 0...135 {
      guard generation == token else { return }
      let d = Demo(tick: tick)
      if d.lost {
        gap()
        delivery.notify(.disconnected, p: p)
        try? await Task.sleep(for: .seconds(3))
        continue
      }
      ingest(d.values, flag: d.active, isStatus: true, off: d.interrupted || d.stopped)
      if tick == 70 { fault("P0401", "03") }
      if d.interrupted { finish() }
      try? await Task.sleep(for: .seconds(1))
    }
  }
  private func monitor(_ token: UUID) async {
    var delay = 2
    while generation == token {
      let transport = Transport()
      link = transport
      state = "connecting"
      do {
        try await transport.open(p, endpoint: endpoint)
        let channel = Channel(transport)
        try await poll(channel)
        return
      } catch {
        transport.close()
        guard generation == token else { return }
        if connected {
          delivery.notify(.disconnected, p: p)
          delay = 2
        }
        if lastInput != nil { gap() }
        finish()
        reported = []
        scanResult = "idle"
        scanPending = false
        if let failure = error as? LinkError {
          switch failure {
          case .incompatible: state = "incompatible"
          case .malformed: state = "badReply"
          default: state = "retry"
          }
        } else {
          state = "retry"
        }
        try? await Task.sleep(for: .seconds(delay))
        delay = min(delay * 2, 60)
      }
    }
  }
  private func poll(_ channel: Channel) async throws {
    let supported = try await channel.initialize()
    try Task.checkCancellation()
    reported = supported
    var queue = try PollQueue(supported: supported)
    var diagnostics = [Request]()
    var nextScan = Date.distantFuture
    var nextDiagnostic = Date.distantPast
    var anyResult = false
    while !Task.isCancelled {
      if calibrationPending && !queue.confirmingStop
        && trip?.vehicleReport?.calibrationState == .notRequested
      {
        do {
          let ids = try await channel.calibration()
          try Task.checkCancellation()
          trip?.vehicleReport?.calibrationIDs = ids
          trip?.vehicleReport?.calibrationState = .read
        } catch LinkError.notAdvertised {
          try Task.checkCancellation()
          trip?.vehicleReport?.calibrationState = .notAdvertised
        } catch LinkError.unsupported {
          try Task.checkCancellation()
          trip?.vehicleReport?.calibrationState = .noDataPID
        } catch LinkError.malformed {
          try Task.checkCancellation()
          trip?.vehicleReport?.calibrationState = .invalidPID
        }
        calibrationPending = false
        save()
        continue
      }
      if trip != nil && diagnostics.isEmpty && (scanPending || Date() >= nextScan) {
        scanPending = false
        scanResult = "scanning"
        lastScan = nil
        scanCodes = []
        diagnostics = Request.faults + Request.frozen
        anyResult = false
        trip?.freeze = [:]
        trip?.freezeCode = nil
      }
      if !diagnostics.isEmpty && Date() >= nextDiagnostic && !queue.confirmingStop {
        let r = diagnostics.removeFirst()
        let raw = try await channel.send(r)
        try Task.checkCancellation()
        if r == Request.frozen.first && raw == "NO DATA" { diagnostics.removeAll() }
        if raw == "NO DATA" {
          if Request.faults.contains(r) { scanResult = "partial" }
        } else {
          do {
            let data = try OBD.payload(raw, for: r)
            if Request.faults.contains(r) {
              for code in try OBD.codes(data) { fault(code, r.text) }
              anyResult = true
            } else if r == Request.frozen.first {
              trip?.freezeCode = try OBD.codes(data, freeze: true).first
              if trip?.freezeCode == nil { diagnostics.removeAll() }
            } else if trip?.freezeCode != nil,
              let id = Int(r.text.dropFirst(2).prefix(2), radix: 16)
            {
              let fields = try OBD.decode(id, data).0
              trip?.freeze.merge(fields) { _, new in new }
            }
          } catch {
            scanResult = "partial"
            if r == Request.frozen.first { diagnostics.removeAll() }
          }
        }
        nextDiagnostic = Date().addingTimeInterval(1)
        if diagnostics.isEmpty {
          lastScan = Date()
          nextScan = Date().addingTimeInterval(180)
          if scanResult != "partial" { scanResult = anyResult ? "read" : "unavailable" }
          save()
        }
        continue
      }
      guard let id = queue.pop(now: Date(), periods: p.periods) else {
        try await Task.sleep(for: .milliseconds(160))
        continue
      }
      let r = try Request.pid(id)
      let raw = try await channel.send(r)
      try Task.checkCancellation()
      // Do not retain fields whose support bits disappeared in a newer response.
      if raw == "NO DATA" {
        trip?.vehicleReport?.failed(id, noData: true, at: Date())
        if id == 12 { throw LinkError.unsupported }
        for metric in OBD.metrics[id] ?? [] { readings[metric] = nil }
        if id == 139 { ingest([:], isStatus: true) } else { refresh(Date()) }
        reported.remove(id)
        queue.ids.removeAll { $0 == id }
        continue
      }
      let bytes: [UInt8]
      let v: Values
      let flag: Bool?
      do {
        bytes = try OBD.payload(raw, for: r)
        (v, flag) = try OBD.decode(id, bytes)
      } catch {
        trip?.vehicleReport?.failed(id, noData: false, at: Date())
        throw error
      }
      for metric in OBD.metrics[id] ?? [] where v[metric] == nil { readings[metric] = nil }
      if let rpm = v[.rpm] { queue.observe(rpm: rpm) }
      ingest(v, flag: flag, isStatus: id == 139, off: queue.stopped, pid: id, bytes: bytes)
      if queue.stopped { return }
    }
  }
}
