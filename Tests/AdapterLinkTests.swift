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
      GATT.candidates(p).map(\.service), ["FFF0", "FFE0", "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"])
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
