import XCTest

@testable import MonitorCore

private final class LinkScript: Adapter {
  var log = [String]()
  var detail = LinkDetail()
  let bitmap: String
  init(_ bitmap: String) { self.bitmap = bitmap }
  func exchange(_ transmission: Transmission) async throws -> String {
    detail.sending(transmission)
    detail.step = .adapterReply
    let command = try XCTUnwrap(detail.command)
    log.append(command)
    switch command {
    case "ATZ": return "ATZ\r\rELM327 v2.2"
    case "0100": return bitmap
    case "010C": throw LinkError.timeout
    default: return "OK"
    }
  }
}

final class AdapterLinkTests: XCTestCase {
  func testAutomaticAndManualGATTSelection() throws {
    var p = Preferences()
    p.mode = .ble
    XCTAssertTrue(GATT.candidates(p).isEmpty)
    p.bluetooth = UUID()
    XCTAssertEqual(p.gattSelection, -1)
    XCTAssertEqual(
      GATT.candidates(p).map(\.service),
      [
        "FFF0", "FFE0", "6E400001-B5A3-F393-E0A9-E50E24DCCA9E", "18F0",
        "E7810A71-73AE-499D-8C15-FAA9AEF0C3F2",
      ])
    p.profile = 1  // Non-default selection from an existing 1.7 installation.
    XCTAssertEqual(GATT.candidates(p), [GATT.profiles[1]])
    p.gattSelection = 0
    p = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
    XCTAssertEqual(GATT.candidates(p), [GATT.profiles[0]])
    p.gattSelection = -1
    XCTAssertEqual(GATT.candidates(p), GATT.profiles)
    p.gattSelection = 999
    XCTAssertTrue(GATT.candidates(p).isEmpty)
    p.mode = .wifi
    p.gattSelection = -1
    XCTAssertTrue(GATT.candidates(p).isEmpty)
  }

  func testOnlyMatchingWritableAndNotifiableCharacteristics() throws {
    let fff0 = GATT.profiles[0]
    let tx = GATT.Attribute(uuid: "FFF2", writable: true, notifiable: false)
    let rx = GATT.Attribute(uuid: "FFF1", writable: false, notifiable: true)
    let other = GATT.Attribute(uuid: "ABCD", writable: true, notifiable: true)
    let result = try XCTUnwrap(fff0.channels(in: [other, rx, tx]))
    XCTAssertEqual(result.write, 2)
    XCTAssertEqual(result.notify, 1)
    XCTAssertNil(fff0.channels(in: [tx, other]))
    XCTAssertNil(fff0.channels(in: [rx, other]))
    XCTAssertNil(fff0.channels(in: [tx, rx, rx]))
    XCTAssertNil(fff0.channels(in: [rx, .init(uuid: "FFF2", writable: false, notifiable: true)]))
    XCTAssertNil(fff0.channels(in: [tx, .init(uuid: "FFF1", writable: true, notifiable: false)]))
    let shared = GATT.Attribute(uuid: "FFE1", writable: true, notifiable: true)
    let single = try XCTUnwrap(GATT.profiles[1].channels(in: [shared]))
    XCTAssertEqual(single.write, single.notify)
    XCTAssertNil(fff0.channels(in: [shared]))
  }

  func testBLEStartupIsNotAnAnswerAndSeparateCRLFDoesNotDisconnect() throws {
    var stream = AdapterStream()
    try stream.feed(Data("\r\nELM327 v1.5\r>".utf8), ble: true)
    XCTAssertNil(stream.response)
    try stream.begin()
    XCTAssertThrowsError(try stream.begin())
    try stream.feed(Data("ATZ\r\rELM".utf8), ble: true)
    XCTAssertNil(stream.response)
    try stream.feed(Data("327 v2.2\r>".utf8), ble: true)
    try stream.feed(Data("\r".utf8), ble: true)
    XCTAssertEqual(stream.response, "ATZ\r\rELM327 v2.2")
    stream.finish()
    try stream.feed(Data("\n".utf8), ble: true)
    try stream.begin()
    XCTAssertNil(stream.response)
    try stream.feed(Data("OK\r>".utf8), ble: true)
    XCTAssertEqual(stream.response, "OK")
  }

  func testLateRepliesMixedPromptsAndExcessDataFailClosed() throws {
    var stream = AdapterStream()
    XCTAssertThrowsError(try stream.feed(Data(">".utf8), ble: false))
    XCTAssertThrowsError(try stream.feed(Data(repeating: 65, count: 4097), ble: true))
    try stream.begin()
    try stream.feed(Data("OK\r>".utf8), ble: true)
    XCTAssertThrowsError(try stream.feed(Data(">".utf8), ble: true))
    stream.finish()
    XCTAssertThrowsError(try stream.feed(Data("7E8 03 41 0D 00\r>".utf8), ble: true))
    var other = AdapterStream()
    try other.begin()
    XCTAssertThrowsError(try other.feed(Data("OK\r>OK\r>".utf8), ble: true))
  }

  @MainActor func testSearchPrefixAndTimeoutWithRedactedDiagnostic() async throws {
    let adapter = LinkScript("SEARCHING...\r7E8 06 41 00 00 10 00 00")
    let channel = Channel(adapter)
    let supported = try await channel.initialize()
    XCTAssertEqual(supported, [12])
    var failure = ConnectionCheck(mode: .ble)
    do {
      _ = try await channel.send(Request.pid(12))
      XCTFail()
    } catch { failure.fail(error, link: adapter.detail) }
    XCTAssertEqual(failure.stage, .checkRPM)
    XCTAssertEqual(failure.reason, "checkTimeout")
    XCTAssertEqual(failure.hint, "checkVehicleHelp")
    XCTAssertEqual(failure.link?.command, "010C")
    let json = String(decoding: try failure.export(), as: UTF8.self)
    XCTAssertTrue(json.contains("010C"))
    XCTAssertFalse(json.contains("7E8"))
    XCTAssertFalse(json.contains("ELM327 v2.2"))
    XCTAssertEqual(adapter.log, Request.setup.map(\.text) + ["0100", "010C"])
    do {
      _ = try await channel.send(Request.pid(12))
      XCTFail()
    } catch LinkError.denied {}
  }

  @MainActor func testSearchingDoesNotAuthorizeOtherResponders() async throws {
    let adapter = LinkScript("SEARCHING...\r7E8 06 41 00 00 10 00 00\r7E9 06 41 00 00 10 00 00")
    let channel = Channel(adapter)
    do {
      _ = try await channel.initialize()
      XCTFail()
    } catch LinkError.malformed {}
    do {
      _ = try await channel.send(Request.pid(12))
      XCTFail()
    } catch LinkError.denied {}
    XCTAssertEqual(adapter.log.last, "0100")
  }

  func testLinkFailureRemembersSpecificBLEStep() throws {
    var failure = ConnectionCheck(mode: .ble)
    var detail = LinkDetail()
    detail.step = .bleSubscribe
    detail.service = "FFF0"
    failure.fail(LinkError.timeout, link: detail)
    XCTAssertEqual(failure.stage, .checkLink)
    XCTAssertEqual(failure.link?.labelKey, "bleSubscribe")
    XCTAssertEqual(failure.hint, "checkBLEHelp")
    XCTAssertNil(failure.link?.command)
    let json = try XCTUnwrap(JSONSerialization.jsonObject(with: failure.export()) as? [String: Any])
    XCTAssertEqual(json["link"] as? [String: String], ["step": "bleSubscribe", "service": "FFF0"])
  }
}

extension AdapterLinkTests {
  func testIOSVlinkSplitProfileAndOldSelection() throws {
    let services = ["180A", "000018f0-0000-1000-8000-00805f9b34fb", "180F"]
    var p = Preferences()
    p.mode = .ble
    p.bluetooth = UUID()
    p.name = "IOS-Vlink"
    let candidates = GATT.candidates(p)
    XCTAssertTrue(candidates.prefix(3).allSatisfy { $0.serviceIndex(in: services) == nil })
    let matches = candidates.filter { $0.serviceIndex(in: services) != nil }
    XCTAssertEqual(matches, [GATT.vgate])
    let profile = try XCTUnwrap(matches.first)
    XCTAssertEqual(profile.serviceIndex(in: services), 1)
    let rx = GATT.Attribute(uuid: "2AF0", writable: false, notifiable: true)
    let tx = GATT.Attribute(
      uuid: "00002af1-0000-1000-8000-00805f9b34fb", writable: true, notifiable: false)
    let channels = try XCTUnwrap(profile.channels(in: [rx, tx]))
    XCTAssertEqual(channels.write, 1)
    XCTAssertEqual(channels.notify, 0)
    XCTAssertNil(profile.channels(in: [rx]))
    XCTAssertNil(
      profile.channels(in: [
        rx, tx, GATT.Attribute(uuid: "2AF1", writable: true, notifiable: false),
      ]))
    p.gattSelection = 0
    XCTAssertEqual(GATT.candidates(p).map(\.service), ["FFF0"])
    XCTAssertNil(GATT.candidates(p).first?.serviceIndex(in: services))
    p.gattSelection = 3
    let restored = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(p))
    XCTAssertEqual(GATT.candidates(restored), [profile])
  }

  func testIOSVlinkSingleChannelRequiresBothPropertiesAndFullUUIDs() throws {
    let service = "e7810a71-73ae-499d-8c15-faa9aef0c3f2"
    let uuid = "bef8d6c9-9c21-4c9e-b632-bd58c1009f9f"
    let profile = GATT.vlinker
    XCTAssertEqual(profile.serviceIndex(in: [service]), 0)
    XCTAssertNil(profile.serviceIndex(in: [service, service.uppercased()]))
    XCTAssertNil(profile.serviceIndex(in: ["E7810A71"]))
    XCTAssertNil(profile.serviceIndex(in: [String(service.dropLast()) + "3"]))
    XCTAssertNil(profile.channels(in: [.init(uuid: uuid, writable: false, notifiable: true)]))
    XCTAssertNil(profile.channels(in: [.init(uuid: uuid, writable: true, notifiable: false)]))
    XCTAssertNil(profile.channels(in: [.init(uuid: "BEF8D6C9", writable: true, notifiable: true)]))
    let channels = try XCTUnwrap(
      profile.channels(in: [.init(uuid: uuid, writable: true, notifiable: true)]))
    XCTAssertEqual(channels.write, channels.notify)
    var p = Preferences()
    p.mode = .ble
    p.bluetooth = UUID()
    p.gattSelection = 4
    XCTAssertEqual(GATT.candidates(p), [profile])
  }

  func testDiscoveryNeverSelectsByNameOrPartialUUID() {
    var p = Preferences()
    p.mode = .ble
    p.bluetooth = UUID()
    p.name = "IOS-Vlink"
    let unsupported = ["000018F0-0000-1000-8000-00805F9B34FA", "FEA0", "180A"]
    XCTAssertTrue(GATT.candidates(p).allSatisfy { $0.serviceIndex(in: unsupported) == nil })
    XCTAssertNil(GATT.vgate.serviceIndex(in: ["18F0", "18f0"]))
    XCTAssertNil(
      GATT.vgate.channels(in: [
        .init(uuid: "2AF0", writable: true, notifiable: false),
        .init(uuid: "2AF1", writable: false, notifiable: true),
      ]))
    XCTAssertNil(
      GATT.vgate.channels(in: [
        .init(uuid: "2AF0", writable: false, notifiable: true),
        .init(uuid: "FFF2", writable: true, notifiable: false),
      ]))
  }

  func testServiceMismatchReportAndHints() throws {
    let vendorID = UUID().uuidString
    var detail = LinkDetail()
    detail.step = .bleServices
    detail.discovery = GATT.Discovery(candidates: [GATT.profiles[0]], services: [vendorID, "18f0"])
    var failure = ConnectionCheck(mode: .ble)
    failure.fail(LinkError.profileMismatch, link: detail)
    XCTAssertEqual(failure.hint, "tryAutoGATT")
    XCTAssertEqual(failure.link?.discovery?.detected, ["18F0"])
    XCTAssertEqual(failure.link?.discovery?.requested, "FFF0")
    XCTAssertEqual(failure.link?.discovery?.otherCount, 1)
    XCTAssertNil(failure.link?.command)
    let exported = String(decoding: try failure.export(), as: UTF8.self)
    XCTAssertFalse(exported.contains(vendorID))
    XCTAssertTrue(exported.contains("18F0"))
    for (services, hint) in [([vendorID], "noKnownGATT"), (["18F0", "18F0"], "ambiguousGATT")] {
      detail.discovery = GATT.Discovery(candidates: GATT.profiles, services: services)
      var check = ConnectionCheck(mode: .ble)
      check.fail(LinkError.profileMismatch, link: detail)
      XCTAssertEqual(check.hint, hint)
    }
  }

  @MainActor func testSuccessfulBLETestShowsOnlySelectedServiceMetadata() async throws {
    let vendorID = UUID().uuidString
    var detail = LinkDetail()
    detail.step = .bleReady
    detail.service = "18F0"
    detail.discovery = GATT.Discovery(candidates: GATT.profiles, services: [vendorID, "18F0"])
    let check = try await ConnectionCheck.run(
      Channel(DemoCheckAdapter()), mode: .ble, openedLink: detail
    ) { _ in }
    XCTAssertEqual(check.result, .checkLimited)
    XCTAssertEqual(check.link?.service, "18F0")
    let report = String(decoding: try check.export(), as: UTF8.self)
    XCTAssertTrue(report.contains("18F0"))
    XCTAssertTrue(report.contains("automatic"))
    XCTAssertFalse(report.contains(vendorID))
    XCTAssertFalse(report.contains("7E8"))
    XCTAssertFalse(report.contains("800"))
  }
}

#if canImport(CoreBluetooth)
  import CoreBluetooth

  extension AdapterLinkTests {
    func testCoreBluetoothRepresentationOfVlinkUUIDs() {
      for profile in [GATT.vgate, GATT.vlinker] {
        let service = CBUUID(string: profile.service).uuidString
        XCTAssertEqual(profile.serviceIndex(in: [service]), 0)
        let characteristics = Set([profile.tx, profile.rx]).map {
          GATT.Attribute(
            uuid: CBUUID(string: $0).uuidString,
            writable: $0 == profile.tx, notifiable: $0 == profile.rx)
        }
        XCTAssertNotNil(profile.channels(in: characteristics))
      }
    }
  }
#endif
