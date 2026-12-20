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
          if let level, let ac, level <= 100, level >= 5, flags % 2 == 1 {
            expected = (ac || [1, 5].contains(flags)) && (level >= 20 || flags < 4)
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
          } else if bit == nil || (owned && bit == false) {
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
    print("Passed", count, "policy checks")
  }
}
