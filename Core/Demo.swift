import Foundation

struct Demo {
  // Compressed timeline, with an explicit interruption and a separate link failure.
  let tick: Int
  var lost: Bool { tick == 105 }
  var stopped: Bool { tick >= 135 }
  var active: Bool { (30..<61).contains(tick) || (85...99).contains(tick) }
  var interrupted: Bool { tick == 100 }
  var values: Values {
    guard !lost else { return [:] }
    let t = Double(tick)
    let speed =
      tick < 6 || stopped || interrupted
      ? 0 : (tick < 30 ? 31 + 18 * sin(t / 3) : 110 + 9 * sin(t / 4))
    let load = 20 + speed / 2 + sin(t) * 7
    let soot =
      tick < 30
      ? 50 + t
      : tick < 61 ? 80 - (t - 30) * 2 : tick < 85 ? 20 + (t - 61) * 2 : max(35, 68 - (t - 85))
    let exhaust = (active ? 592.0 : 210) + load
    let rpm = stopped || interrupted ? 0 : 820 + speed * 12 + sin(t) * 100
    return [
      .speed: speed, .rpm: rpm, .coolant: min(91, 16 + t * 2), .oil: min(97, 14 + t * 1.6),
      .intake: 32, .ambient: 16, .load: load, .map: 101 + load * 1.7, .barometer: 101,
      .rail: 280 + load * 12, .railTarget: 290 + load * 12, .boostTarget: 1 + load * 0.018,
      .boostActual: 1 + load * 0.018 + sin(t) * 0.04, .boostDeviation: sin(t) * 0.04,
      .egt1: exhaust + 55, .egt2: exhaust + 30, .egt3: exhaust, .egt4: exhaust - 25,
      .intervalMinutes: 455, .interval: 398, .trigger: soot + 3,
      .maf: load * 1.8, .pedal: load * 0.5, .egr: 17, .egrTarget: 19,
      .volts: (12...16).contains(tick) ? 11.4 : (rpm == 0 ? 12.5 : 14.2),
      .rate: 0.6 + speed * 0.045, .runtime: t, .odometer: 182420 + t * 0.02,
      .differential: soot * 0.6, .inlet: exhaust, .outlet: exhaust - 25,
      .soot: soot, .grams: soot * 0.3, .ash: 11,
      .since: tick < 61 ? 328 + t * 0.02 : (t - 61) * 0.03,
    ]
  }
}

extension Demo {
  // Synthetic ELM replies pass through the same parser, without opening a channel.
  func diagnosticScan(at time: Date) throws -> DTCScan? {
    let stored: String
    switch tick {
    case 8, 120: stored = "7E8 02 43 00"
    case 70: stored = "7E8 04 43 01 04 01"
    case 90: stored = "NO DATA"
    default: return nil
    }
    var replies = [stored, "7E8 02 47 00", "7E8 02 4A 00"]
    if tick == 70 {
      replies += [
        "7E8 05 42 02 00 04 01", "7E8 05 42 0C 00 1F 40",
        "7E8 04 42 0D 00 64", "7E8 04 42 05 00 82", "7E8 04 42 04 00 80",
      ]
    } else {
      replies.append("NO DATA")
    }
    var scan = DTCScan(at: time, demo: true)
    for reply in replies {
      guard let request = scan.next else { throw LinkError.malformed }
      try scan.receive(reply, for: request, at: time)
    }
    return scan
  }
}
