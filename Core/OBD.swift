import Foundation

enum OBD {
  // ISO 15765-4, 11 bit IDs, ELM headers on, no DLC. Reject mixed responders.
  static func payload(_ text: String, for request: Request) throws -> [UInt8] {
    if text == "NO DATA" { throw LinkError.unsupported }
    var result = [UInt8]()
    var length = 0
    var sequence = 1
    for line in text.split(whereSeparator: { $0.isNewline }) {
      let tokens = line.split(whereSeparator: { $0.isWhitespace })
      guard tokens.first == "7E8", (3...9).contains(tokens.count) else { throw LinkError.malformed }
      var b = try tokens.dropFirst().map { token -> UInt8 in
        guard token.count == 2, token.allSatisfy({ $0.isHexDigit }),
          let byte = UInt8(token, radix: 16)
        else { throw LinkError.malformed }
        return byte
      }
      let pci = Int(b.removeFirst())
      if length == 0 {
        if (1...7).contains(pci) {
          length = pci
        } else if (16...31).contains(pci), b.count == 7 {
          length = (pci & 15) * 256 + Int(b.removeFirst())
          guard (8...512).contains(length) else { throw LinkError.malformed }
        } else {
          throw LinkError.malformed
        }
      } else {
        guard result.count < length, pci == 32 + (sequence % 16) else { throw LinkError.malformed }
        sequence += 1
      }
      guard b.count >= min(length - result.count, sequence == 1 && length > 7 ? 6 : 7) else {
        throw LinkError.malformed
      }
      result += b.prefix(length - result.count)
    }
    let query = request.text
    guard let mode = UInt8(query.prefix(2), radix: 16), mode <= 10,
      result.count == length, result.first == mode + 64
    else { throw LinkError.malformed }
    result.removeFirst()
    if query.count >= 4 {
      guard result.first == UInt8(query.dropFirst(2).prefix(2), radix: 16) else {
        throw LinkError.malformed
      }
      result.removeFirst()
    }
    if mode == 2 {
      guard result.first == 0 else { throw LinkError.malformed }
      result.removeFirst()
    }
    return result
  }

  static func calibrationIDs(_ data: [UInt8]) throws -> [String] {
    guard let count = data.first, count > 0, data.count == 1 + 16 * Int(count) else {
      throw LinkError.malformed
    }
    return try stride(from: 1, to: data.count, by: 16).map { offset in
      let record = data[offset..<(offset + 16)]
      let field = record.prefix(while: { $0 != 0 })
      guard field.allSatisfy({ (32...126).contains($0) }),
        record.dropFirst(field.count).allSatisfy({ $0 == 0 || $0 == 32 }),
        let id = String(bytes: field, encoding: .ascii)?.trimmingCharacters(in: .whitespaces),
        !id.isEmpty
      else { throw LinkError.malformed }
      return id
    }
  }

  static func supported(_ b: [UInt8], base: Int) throws -> Set<Int> {
    guard b.count == 4 else { throw LinkError.malformed }
    return Set((0..<32).compactMap { i in (b[i / 8] & (128 >> (i % 8))) != 0 ? base + i + 1 : nil })
  }
  static func codes(_ bytes: [UInt8], freeze: Bool = false) throws -> [String] {
    let pairs = freeze ? bytes : Array(bytes.dropFirst())
    guard pairs.count.isMultiple(of: 2),
      freeze ? pairs.count == 2 : bytes.first.map({ Int($0) * 2 == pairs.count }) == true
    else { throw LinkError.malformed }
    return stride(from: 0, to: pairs.count, by: 2).compactMap { i in
      let a = pairs[i]
      let b = pairs[i + 1]
      guard a != 0 || b != 0 else { return nil }
      return ["P", "C", "B", "U"][Int(a >> 6)] + String(format: "%02X%02X", Int(a & 63), Int(b))
    }
  }

  static let metrics: [Int: [Metric]] = [
    4: [.load], 5: [.coolant], 11: [.map, .boost], 12: [.rpm], 13: [.speed], 15: [.intake],
    16: [.maf],
    31: [.runtime], 35: [.rail], 44: [.egrTarget], 51: [.barometer], 66: [.volts], 70: [.ambient],
    73: [.pedal],
    92: [.oil], 94: [.rate, .consumption], 105: [.egr], 109: [.railTarget],
    112: [.boostTarget, .boostActual, .boostDeviation], 120: [.egt1, .egt2, .egt3, .egt4],
    122: [.differential], 124: [.inlet, .outlet], 139: [.trigger, .interval, .intervalMinutes],
    166: [.odometer],
  ]
  static func decode(_ id: Int, _ b: [UInt8]) throws -> (Values, Bool?) {
    let lengths = [
      12: 2, 16: 2, 31: 2, 35: 2, 66: 2, 94: 2, 105: 7, 109: 11, 112: 10, 120: 9, 122: 7, 124: 9,
      139: 7,
      166: 4,
    ]
    guard let metric = metrics[id]?.first, b.count == lengths[id, default: 1] else {
      throw LinkError.malformed
    }
    let a = Double(b[0])
    func word(_ i: Int = 0) -> Double { Double(b[i]) * 256 + Double(b[i + 1]) }
    var values = Values()
    var status: Bool?
    switch id {
    case 4, 44, 73: values[metric] = a * 100 / 255
    case 5, 15, 70, 92: values[metric] = a - 40
    case 12: values[metric] = word() / 4
    case 16: values[metric] = word() / 100
    case 31: values[metric] = word()
    case 35: values[metric] = word() / 10
    case 66: values[metric] = word() / 1000
    case 94: values[metric] = word() / 20
    case 105: if b[0] & 2 != 0 { values[metric] = Double(b[2]) * 100 / 255 }
    case 109: if b[0] & 1 != 0 { values[metric] = word(1) / 10 }
    case 112:
      if b[0] & 1 != 0 { values[.boostTarget] = word(1) / 3200 }
      if b[0] & 2 != 0 { values[.boostActual] = word(3) / 3200 }
      if let actual = values[.boostActual], let target = values[.boostTarget] {
        values[.boostDeviation] = actual - target
      }
    case 120:
      for (i, sensor) in [Metric.egt1, .egt2, .egt3, .egt4].enumerated() where b[0] & (1 << i) != 0
      {
        values[sensor] = word(1 + 2 * i) / 10 - 40
      }
    case 122: if b[0] & 1 != 0 { values[metric] = Double(Int16(bitPattern: UInt16(word(1)))) / 10 }
    case 124:
      if b[0] & 1 != 0 { values[.inlet] = word(1) / 10 - 40 }
      if b[0] & 2 != 0 { values[.outlet] = word(3) / 10 - 40 }
    case 139:
      if b[0] & 1 != 0 { status = b[1] & 1 != 0 }
      if b[0] & 16 != 0 { values[.trigger] = Double(b[2]) * 100 / 255 }
      if b[0] & 32 != 0 { values[.intervalMinutes] = word(3) }
      if b[0] & 64 != 0 { values[.interval] = word(5) }
    case 166: values[metric] = (word() * 65536 + word(2)) / 10
    default: values[metric] = a
    }
    return (values, status)
  }
}
struct PollQueue {
  var ids: [Int]
  private var due = [Int: Date]()
  private var consecutiveStops = 0
  var confirmingStop: Bool { consecutiveStops > 0 }
  var stopped: Bool { consecutiveStops >= 3 }
  mutating func observe(rpm: Double) { consecutiveStops = rpm == 0 ? consecutiveStops + 1 : 0 }
  init(supported: Set<Int>) throws {
    guard supported.contains(12) else { throw LinkError.incompatible }
    ids = Request.sensors.filter(supported.contains)
  }
  mutating func pop(now: Date, periods: [Metric: Int]) -> Int? {
    guard !stopped else { return nil }
    let eligible = ids.filter {
      (!confirmingStop || $0 == 12) && due[$0, default: .distantPast] <= now
    }
    guard
      let id = eligible.contains(12)
        ? 12 : eligible.min(by: { due[$0, default: .distantPast] < due[$1, default: .distantPast] })
    else { return nil }
    let seconds = OBD.metrics[id]?.compactMap { periods[$0] }.min() ?? (id == 13 ? 2 : 5)
    due[id] = now.addingTimeInterval(id == 12 ? 2 : Double(min(10, max(1, seconds))))
    return id
  }
}
