import XCTest

@testable import MonitorCore

@MainActor private final class CheckAdapter: Adapter {
  let demo = DemoCheckAdapter()
  var replies: [String: String]
  var log = [String]()
  init(_ replies: [String: String] = [:]) { self.replies = replies }
  func exchange(_ transmission: Transmission) async throws -> String {
    let command = String(decoding: transmission.bytes.dropLast(), as: UTF8.self)
    log.append(command)
    if let reply = replies[command] { return reply }
    return try await demo.exchange(transmission)
  }
}

final class ConnectionCheckTests: XCTestCase {
  func testStrictPrivateIPv4() {
    for ip in ["10.0.0.1", "172.16.0.1", "172.31.255.254", "192.168.0.10"] {
      XCTAssertTrue(AdapterSettings.privateIPv4(ip), ip)
    }
    for ip in [
      "", "8.8.8.8", "192.169.1.1", "172.15.0.1", "172.32.0.1", "192.168.1", "10.1..2", "10.1.2.3.",
      "10.0.0.256", "10.0.0.-1", "10.01.2.3", "10.1.2.3\n", "localhost", "10.+1.2.3", "127.0.0.1",
    ] {
      XCTAssertFalse(AdapterSettings.privateIPv4(ip), ip)
    }
  }

  func testModeSpecificConfiguration() {
    var p = Preferences()
    func issue(_ service: Bool = false) -> AdapterSettings.Issue? {
      AdapterSettings.issue(p, serviceSelected: service, profiles: GATT.profiles.indices)
    }
    XCTAssertNil(issue())
    p.mode = .ble
    XCTAssertEqual(issue(), .chooseBLE)
    p.bluetooth = UUID()
    XCTAssertNil(issue())
    p.profile = GATT.profiles.count
    XCTAssertEqual(issue(), .invalidProfile)
    p.mode = .wifi
    for port in [-1, 0, 65536] {
      p.port = port
      XCTAssertEqual(issue(), .invalidPort)
    }
    for port in [1, 65535] {
      p.port = port
      XCTAssertNil(issue())
    }
    p.host = "not an address"
    XCTAssertEqual(issue(), .invalidAddress)
    XCTAssertNil(issue(true))
  }

  @MainActor func testDemoUsesOnlyApprovedReadsAndRedactsMeasurements() async throws {
    let adapter = CheckAdapter()
    var progress = [ConnectionCheck.Stage]()
    let c = try await ConnectionCheck.run(Channel(adapter), mode: .demo) {
      progress.append($0.stage)
    }
    XCTAssertEqual(progress.first, .checkELM)
    XCTAssertEqual(progress.dropFirst().first, .checkMap)
    XCTAssertEqual(progress.last, .checkDPF)
    XCTAssertEqual(
      adapter.log,
      Request.setup.map(\.text) + [
        "0100", "0120", "0140", "0160", "0180", "010C", "018B", "017A", "017C",
      ])
    XCTAssertEqual(c.result, .checkLimited)
    XCTAssertEqual(c.supportedCount, 4)
    XCTAssertEqual(c.regenerating, false)
    XCTAssertEqual(c.values[.differential], 5)
    XCTAssertEqual(c.values[.inlet], 200)
    XCTAssertEqual(c.values[.rpm], 800)
    XCTAssertNil(c.values[.outlet])
    XCTAssertEqual(c.outcomes["outlet"], .missingField)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: c.export()) as? [String: Any])
    XCTAssertEqual(Set(json.keys), ["mode", "stage", "result", "supportedCount", "outcomes"])
    XCTAssertEqual(json["mode"] as? String, "demo")
    XCTAssertEqual((json["outcomes"] as? [String: String])?["status"], "observedPID")
  }

  @MainActor func testZeroRPMStopsBeforeDPF() async throws {
    let adapter = CheckAdapter(["010C": "7E8 04 41 0C 00 00"])
    let check = try await ConnectionCheck.run(Channel(adapter), mode: .ble) { _ in }
    XCTAssertEqual(check.result, .checkEngineOff)
    XCTAssertEqual(check.values[.rpm], 0)
    XCTAssertNil(check.outcomes["inlet"])
    XCTAssertEqual(adapter.log.last, "010C")
  }

  @MainActor func testUnadvertisedSensorsSkipped() async throws {
    let adapter = CheckAdapter(["0100": "7E8 06 41 00 00 10 00 00"])
    let check = try await ConnectionCheck.run(Channel(adapter), mode: .wifi) { _ in }
    XCTAssertEqual(adapter.log, Request.setup.map(\.text) + ["0100", "010C"])
    XCTAssertEqual(check.result, .checkLimited)
    XCTAssertEqual(check.outcomes["status"], .notAdvertised)
    XCTAssertNil(check.regenerating)
  }

  @MainActor func testCompleteAndNoData() async throws {
    let full = "7E8 10 0B 41 7C 03 09 60 01\r7E8 21 90 00 00 00 00"
    let adapter = CheckAdapter(["017C": full])
    let check = try await ConnectionCheck.run(Channel(adapter), mode: .ble) { _ in }
    XCTAssertEqual(check.result, .checkPassed)
    XCTAssertEqual(check.values[.outlet], 0)
    let missing = CheckAdapter(["018B": "NO DATA", "017C": full])
    let partial = try await ConnectionCheck.run(Channel(missing), mode: .ble) { _ in }
    XCTAssertEqual(partial.result, .checkLimited)
    XCTAssertEqual(partial.outcomes["status"], .noDataPID)
    XCTAssertNil(partial.regenerating)
    XCTAssertEqual(partial.outcomes["outlet"], .observedPID)
  }

  @MainActor func testMalformedStopsAndReportsStage() async throws {
    var last = ConnectionCheck(mode: .wifi)
    let adapter = CheckAdapter(["018B": "7E9 03 41 8B 00"])
    do {
      _ = try await ConnectionCheck.run(Channel(adapter), mode: .wifi) { last = $0 }
      XCTFail("Accepted invalid response")
    } catch { last.fail(error) }
    XCTAssertEqual(last.result, .checkFailed)
    XCTAssertEqual(last.stage, .checkDPF)
    XCTAssertEqual(last.outcomes["status"], .invalidPID)
    XCTAssertEqual(last.reason, "invalidPID")
    XCTAssertEqual(adapter.log.last, "018B")
  }

  @MainActor func testRPMNotSupportedAndCancellation() async throws {
    var last = ConnectionCheck(mode: .ble)
    let adapter = CheckAdapter(["0100": "7E8 06 41 00 00 00 00 00"])
    do {
      _ = try await ConnectionCheck.run(Channel(adapter), mode: .ble) { last = $0 }
      XCTFail("Missing RPM accepted")
    } catch { last.fail(error) }
    XCTAssertEqual(last.reason, "checkMissingRPM")
    XCTAssertEqual(last.stage, .checkMap)
    XCTAssertEqual(adapter.log.last, "0100")
    let cancelled = CheckAdapter()
    let task = Task { try await ConnectionCheck.run(Channel(cancelled), mode: .demo) { _ in } }
    task.cancel()
    do {
      _ = try await task.value
      XCTFail()
    } catch is CancellationError {}
    XCTAssertTrue(cancelled.log.isEmpty)
  }

  func testFailureReasonsAndCancellationAreTerminal() {
    for (error, key) in [
      (LinkError.bluetoothOff, "bluetoothOff"), (.bluetoothDenied, "bluetoothDenied"),
      (.profileMismatch, "invalidProfile"), (.timeout, "checkTimeout"), (.lost, "checkLost"),
    ] {
      var c = ConnectionCheck(mode: .ble)
      c.fail(error)
      c.fail(CancellationError())
      XCTAssertEqual(c.result, .checkFailed)
      XCTAssertEqual(c.reason, key)
    }
    var c = ConnectionCheck(mode: .wifi)
    c.fail(CancellationError())
    c.fail(LinkError.timeout)
    XCTAssertEqual(c.result, .checkCancelled)
    XCTAssertNil(c.reason)
  }
}
