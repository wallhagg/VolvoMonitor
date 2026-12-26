import Combine
import Foundation
import Network

@MainActor final class Monitor: ObservableObject {
  @Published var p: Preferences {
    didSet {
      UserDefaults.standard.set(try? JSONEncoder().encode(p), forKey: "settings")
      if oldValue.mode != p.mode || oldValue.gattSelection != p.gattSelection
        || oldValue.bluetooth != p.bluetooth
        || oldValue.host != p.host || oldValue.port != p.port
      {
        clearCheck()
      }
      if oldValue.mode != p.mode {
        devices = [:]
        services = []
        discoveryMessage = nil
        stop()
        endpoint = nil
        load()
      } else if oldValue.days != p.days && !running {
        load()
      }
      if Preferences.watchedMetrics.contains(where: { oldValue.threshold($0) != p.threshold($0) }) {
        expireEvents(at: Date())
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
  @Published var endpoint: NWEndpoint? {
    didSet { if endpoint != oldValue { clearCheck() } }
  }
  @Published private(set) var check: ConnectionCheck?
  @Published private(set) var lastLinkFailure: ConnectionCheck?
  @Published private(set) var lastMonitoringIssue: MonitoringIssue?
  @Published private(set) var activeService: String?
  @Published private(set) var discovering = false
  @Published private(set) var discoveryMessage: String?
  private var checkTask: Task<Void, Never>?
  private var checkLink: Transport?
  private var checkToken: UUID?
  var testing: Bool { check != nil && check?.result == nil }
  var configurationIssue: AdapterSettings.Issue? {
    AdapterSettings.issue(p, serviceSelected: endpoint != nil, profiles: GATT.profiles.indices)
  }
  @Published var problem = false
  private var draft: DTCScan?
  var scanHistory: [DTCScan] {
    history.flatMap { $0.scans ?? [] }.filter { $0.id != draft?.id }.sorted {
      $0.started > $1.started
    }
  }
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
  private(set) var trends = LiveHistory()
  private var lastFlag: Date?
  private var lastSaved = Date.distantPast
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
    lastMonitoringIssue = nil
    store = nil
    do {
      let storage = try Store(demo: demo)
      history = try storage.load(days: p.days)
      lastMonitoringIssue = history.lazy.compactMap { $0.vehicleReport?.lastIssue }.first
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
  func startCheck() {
    guard !running, !testing, configurationIssue == nil else { return }
    endDiscovery()
    let token = UUID()
    let settings = p
    let address = endpoint
    checkToken = token
    lastLinkFailure = nil
    check = ConnectionCheck(mode: settings.mode)
    checkTask = Task {
      guard checkToken == token, !Task.isCancelled else { return }
      defer {
        if checkToken == token {
          checkLink?.close()
          checkLink = nil
          checkTask = nil
          checkToken = nil
        }
      }
      do {
        let channel: Channel
        if settings.mode == .demo {
          channel = Channel(DemoCheckAdapter())
        } else {
          let transport = Transport()
          checkLink = transport
          try await transport.open(settings, endpoint: address)
          try Task.checkCancellation()
          channel = Channel(transport)
        }
        let result = try await ConnectionCheck.run(
          channel, mode: settings.mode, openedLink: checkLink?.detail
        ) { snapshot in
          if self.checkToken == token { self.check = snapshot }
        }
        if checkToken == token { check = result }
      } catch {
        if checkToken == token { check?.fail(error, link: checkLink?.detail) }
      }
    }
  }

  #if targetEnvironment(simulator)
    // Invoked only by the simulator smoke test on an empty demo store.
    func verifyDemoCheck() async {
      guard demo, !running, history.isEmpty else { return }
      startCheck()
      precondition(testing)
      cancelCheck()
      precondition(check?.result == .checkCancelled && !testing)
      startCheck()
      await checkTask?.value
      precondition(check?.result == .checkLimited && check?.mode == .demo)
      precondition(check?.outcomes["outlet"] == .missingField && check?.values[.rpm] == 800)
      precondition(!testing && !connected && checkLink == nil && values.isEmpty)
      precondition(history.isEmpty && trip == nil && !running)
    }
  #endif

  func cancelCheck() {
    guard testing else { return }
    checkToken = nil
    checkTask?.cancel()
    checkTask = nil
    checkLink?.close()
    checkLink = nil
    check?.fail(CancellationError())
  }
  func clearCheck() {
    cancelCheck()
    check = nil
    lastLinkFailure = nil
  }
  func discover() {
    guard !running, !testing, !demo else { return }
    endDiscovery()
    discoveryMessage = nil
    discovering = true
    devices = [:]
    services = []
    let s = Transport()
    scanner = s
    s.onDevice = { [weak self] id, name in self?.devices[id] = name }
    s.onService = { [weak self] list in self?.services = list }
    s.onDiscoveryFailure = { [weak self] failure in
      guard let self else { return }
      self.endDiscovery()
      var diagnostic = ConnectionCheck(mode: self.p.mode)
      diagnostic.fail(failure)
      self.discoveryMessage = diagnostic.reason
    }
    if p.mode == .ble { s.scan() } else { s.browse() }
    Task { [weak self, weak s] in
      try? await Task.sleep(for: .seconds(20))
      guard let self, let s, self.scanner === s else { return }
      self.endDiscovery()
      if self.devices.isEmpty && self.services.isEmpty { self.discoveryMessage = "nothingFound" }
    }
  }
  func endDiscovery() {
    discovering = false
    scanner?.close()
    scanner = nil
  }
  func toggle() {
    if running {
      stop()
      return
    }
    guard !testing, configurationIssue == nil else { return }
    guard store != nil else {
      problem = true
      return
    }
    endDiscovery()
    clearCheck()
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
    draft = nil
    if let t = trip {
      if t.active != nil { trip?.detect(nil, at: t.last, values: [:]) }
      trip?.events?.interrupt(.monitoringEnded)
      trip?.closed = true
      save()
    }
    trip = nil
    connected = false
    activeService = nil
    lastInput = nil
    resumeAfterGap = false
    lastFlag = nil
    readings = [:]
    trends = LiveHistory()
    values = [:]
    status = .unknown
    publish(true)
  }
  private func save(_ sample: Sample? = nil) {
    guard let t = trip else { return }
    if history.first?.id == t.id { history[0] = t } else { history.insert(t, at: 0) }
    do { try store?.save(t, sample: sample) } catch { problem = true }
    if sample != nil { lastSaved = Date() }
  }
  private func noteIssue(_ effect: MonitoringIssue.Effect, reason: String) {
    guard trip?.vehicleReport != nil else { return }
    let issue = MonitoringIssue(
      mode: p.mode, effect: effect, link: link?.detail, reason: reason, at: Date())
    trip?.vehicleReport?.lastIssue = issue
    lastMonitoringIssue = issue
  }
  private func gap() {
    if connected { delivery.notify(.disconnected, p: p) }
    if var t = trip {
      t.events?.interrupt(.readingLost, at: Date())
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
    trends = LiveHistory()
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
  private func expireEvents(at now: Date) {
    if trip?.events?.expire(current: values, at: now, preferences: p) == true { save() }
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
    trends.invalidateMissing(in: values)
    expireEvents(at: now)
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
    if lastLinkFailure != nil { lastLinkFailure = nil }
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
      if !values.isEmpty { values[.average] = t.average }
      trip = t
    }
    trends.record(input: input, current: values, at: now)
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
    let events = trip?.events?.observe(input, current: values, at: now, preferences: p)
    for event in events?.started ?? [] { delivery.notify(event, p: p) }
    if now.timeIntervalSince(lastSaved) >= 5 || old != status || events?.changed == true {
      save(Sample(time: now, values: values))
    }
    publish()
  }
  private func keep(_ scan: DTCScan) {
    guard trip != nil, scan.demo == demo else { return }
    trip?.keep(scan)
    for fault in scan.faults where known.insert(fault.id).inserted {
      delivery.notify(.newFault, p: p)
    }
    scanResult = scan.next == nil ? scan.status : "scanning"
    save()
  }
  private func simulate(_ token: UUID) async {
    for tick in 0...135 {
      guard generation == token else { return }
      let d = Demo(tick: tick)
      if d.lost {
        gap()
        #if targetEnvironment(simulator)
          if ProcessInfo.processInfo.arguments.contains("-MonitorDemoSmoke") {
            precondition(trends.latest(.rpm) == nil && values.isEmpty && !connected)
            precondition(
              trends.points(.speed, window: .fiveMinutes, now: Date(), imperial: false).isEmpty)
          }
        #endif
        try? await Task.sleep(for: .seconds(3))
        continue
      }
      ingest(d.values, flag: d.active, isStatus: true, off: d.interrupted || d.stopped)
      #if targetEnvironment(simulator)
        if tick == 45 && ProcessInfo.processInfo.arguments.contains("-MonitorDemoSmoke") {
          let points = trends.points(.inlet, window: .fiveMinutes, now: Date(), imperial: false)
          precondition(points.count > 1 && points.last?.value == values[.inlet])
          precondition(trends.latest(.rpm) == last)
        }
      #endif
      if let scan = try? d.diagnosticScan(at: Date()) { keep(scan) }
      if d.interrupted { finish() }
      try? await Task.sleep(for: .seconds(1))
    }
  }
  private func monitor(_ token: UUID) async {
    var delay = 2
    while generation == token {
      let transport = Transport()
      link = transport
      transport.onOpening = { [weak self] detail in
        guard let self, self.generation == token else { return }
        self.state = detail.labelKey
        if detail.step == .bleReady { self.activeService = detail.service }
      }
      state = "connecting"
      do {
        try await transport.open(p, endpoint: endpoint)
        let channel = Channel(transport)
        try await poll(channel)
        return
      } catch {
        transport.close()
        guard generation == token else { return }
        var failure = ConnectionCheck(mode: p.mode)
        failure.fail(error, link: transport.detail)
        lastLinkFailure = failure
        if let reason = failure.reason { noteIssue(.monitoringInterrupted, reason: reason) }
        if connected { delay = 2 }
        if lastInput != nil { gap() }
        finish()
        reported = []
        scanResult = "idle"
        scanPending = false
        if let failure = error as? LinkError {
          switch failure {
          case .bluetoothDenied: state = "bluetoothDenied"
          case .bluetoothOff: state = "bluetoothOff"
          case .bleUnavailable: state = "bleUnavailable"
          case .profileMismatch: state = "invalidProfile"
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
    let supported = try await channel.initialize { self.state = "checkMap" }
    try Task.checkCancellation()
    reported = supported
    state = "checkRPM"
    var queue = try PollQueue(supported: supported)
    var nextScan = Date.distantFuture
    var nextDiagnostic = Date.distantPast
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
      if trip != nil && draft == nil && (scanPending || Date() >= nextScan) {
        scanPending = false
        scanResult = "scanning"
        draft = DTCScan(at: Date(), demo: false)
      }
      if var scan = draft, let request = scan.next,
        Date() >= nextDiagnostic && !queue.confirmingStop
      {
        let raw = try await channel.send(request)
        try Task.checkCancellation()
        try scan.receive(raw, for: request, at: Date())
        nextDiagnostic = Date().addingTimeInterval(1)
        if scan.next == nil {
          draft = nil
          nextScan = Date().addingTimeInterval(180)
        } else {
          draft = scan
        }
        keep(scan)
        continue
      }
      guard let id = queue.pop(now: Date(), periods: p.periods) else {
        try await Task.sleep(for: .milliseconds(160))
        continue
      }
      let reading: Channel.LiveRead
      do {
        reading = try await channel.readSensor(id)
      } catch {
        try Task.checkCancellation()
        if let error = error as? LinkError, error == .malformed || error == .unsupported {
          trip?.vehicleReport?.failed(id, noData: error == .unsupported, at: Date())
        }
        throw error
      }
      try Task.checkCancellation()
      switch reading {
      case .unavailable(let noData):
        trip?.vehicleReport?.failed(id, noData: noData, at: Date())
        if !noData { noteIssue(.sensorSkipped, reason: "invalidPID") }
        for metric in OBD.metrics[id] ?? [] { readings[metric] = nil }
        if id == 139 { ingest([:], isStatus: true) } else { refresh(Date()) }
        reported.remove(id)
        queue.ids.removeAll { $0 == id }
        save()
      case .sample(let bytes, let v, let flag):
        // Do not retain fields whose support bits disappeared in a newer response.
        for metric in OBD.metrics[id] ?? [] where v[metric] == nil { readings[metric] = nil }
        if let rpm = v[.rpm] { queue.observe(rpm: rpm) }
        ingest(v, flag: flag, isStatus: id == 139, off: queue.stopped, pid: id, bytes: bytes)
        if queue.stopped { return }
      }
    }
  }
}
