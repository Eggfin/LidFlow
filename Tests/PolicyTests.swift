import Foundation

@main struct PolicyTests {
  static func main() {
    var count = 0
    for level in [nil, -1, 0, 4, 5, 19, 20, 21, 100, 101] as [Int?] {
      for ac in [nil, false, true] as [Bool?] {
        for flags in 0...7 {
          let actual = Policy.target(
            enabled: flags & 1 != 0, acOnly: flags & 2 != 0, protect: flags & 4 != 0, ac: ac,
            percent: level)
          var expected = false
          if let level, level <= 100, level > 5, flags % 2 == 1 {
            expected = (ac == true || [1, 5].contains(flags)) && (level > 20 || flags < 4)
          }
          precondition(expected == actual)
          count += 1
        }
      }
    }
    for bit in [nil, false, true] as [Bool?] {
      for owned in [false, true] {
        for wanted in [false, true] {
          let result = Policy.action(owned: owned, disabled: bit, wanted: wanted)
          if owned && !wanted {
            precondition(result == .restore)
          } else if owned && bit == false {
            precondition(result == .recheck)
          } else if bit == nil {
            precondition(result == .stop)
          } else if !owned && bit == true {
            precondition(result == .conflict)
          } else if wanted && !owned {
            precondition(result == .enable)
          } else {
            precondition(result == .keep)
          }
          count += 1
        }
      }
    }
    for t in 5...95 {
      for only in [true, false] {
        for protection in [true, false] {
          let b = Policy.request(enabled: true, acOnly: only, protect: protection, threshold: t)
          let limit = protection ? t : 5
          precondition(Int(b & 127) == limit && (b & 128 != 0) == only)
          for source in [true, nil, false, true] as [Bool?] {
            for charge in [limit - 1, limit, limit + 1] {
              let wanted = Policy.target(
                enabled: b != 0, acOnly: b & 128 != 0, protect: true, ac: source, percent: charge,
                threshold: Int(b & 127))
              precondition(wanted == (charge > limit && (!only || source == true)))
              count += 1
            }
          }
        }
      }
    }
    for mask in 0..<32 {
      var budget = Policy.RepairBudget()
      let permitted = budget.consider(
        owned: mask & 1 != 0, confirmedOff: mask & 2 != 0, lidOpen: mask & 4 != 0,
        wanted: mask & 8 != 0, live: mask & 16 != 0)
      precondition(permitted == (mask == 31))
      let next = budget.consider(
        owned: true, confirmedOff: true, lidOpen: true, wanted: true, live: true)
      precondition(next == !permitted)
      precondition(
        !budget.consider(owned: true, confirmedOff: true, lidOpen: true, wanted: true, live: true))
      count += 3
    }
    print("Passed", count, "policy checks")
  }
}
