import Foundation

enum Authorization {
  static func quote(_ s: String) -> String {
    "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
  }
  static func execute(_ command: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    p.arguments = [
      "-e",
      "on run argv\n do shell script (item 1 of argv) with administrator privileges with prompt \"LidFlow 需要管理员权限来管理合盖睡眠并保护原有电源设置。\"\nend run",
      command,
    ]
    do {
      try p.run()
      p.waitUntilExit()
      return p.terminationStatus == 0
    } catch { return false }
  }
  static func install() -> Bool {
    guard let path = Bundle.main.url(forResource: "LidFlowGuard", withExtension: nil)?.path else {
      return false
    }
    let job: [String: Any] = [
      "Label": Link.label,
      "ProgramArguments": [Link.dir + "/guard", String(getuid()), String(getpid())],
      "RunAtLoad": true, "KeepAlive": ["SuccessfulExit": false], "ThrottleInterval": 3,
    ]
    guard
      let data = try? PropertyListSerialization.data(
        fromPropertyList: job, format: .xml, options: 0)
    else { return false }
    return execute(
      """
      set -eu
      export PATH=/usr/bin:/bin:/usr/sbin:/sbin
      umask 022
      d=\(Link.dir)
      f=\(Link.plist)
      ticket=/private/var/run/local.lidflow.ticket
      test ! -e "$f" && test ! -e "$d" || exit 1
      if launchctl print system/\(Link.label) >/dev/null 2>&1; then exit 2; fi
      mkdir -m 755 "$d"
      trap 'rm -f "$d/guard" "$d/job" "$ticket" "$f"; rmdir "$d"' EXIT
      cat \(quote(path)) > "$d/guard"
      test "$(shasum -a 256 "$d/guard" | cut -d' ' -f1)" = \(guardDigest)
      chmod 755 "$d/guard"
      echo '\(data.base64EncodedString())' | base64 -D > "$d/job"
      plutil -lint "$d/job" >/dev/null
      touch "$ticket"
      mv "$d/job" "$f"
      trap - EXIT
      launchctl bootstrap system "$f"
      """)
  }
  static func recover() -> Bool {
    execute(
      """
      set -eu
      export PATH=/usr/bin:/bin:/usr/sbin:/sbin
      d=\(Link.dir)
      launchctl bootout system/\(Link.label) 2>/dev/null || true
      if launchctl print system/\(Link.label) >/dev/null 2>&1; then exit 1; fi
      if test -f "$d/original-0"; then
          pmset -a disablesleep 0
          test "$(pmset -g | awk '$1=="SleepDisabled"{print $2}')" = 0
          rm -f "$d/original-0"
      fi
      rm -f \(Link.plist) "$d/guard" "$d/control" "$d/job" /private/var/run/local.lidflow.ticket
      if test -d "$d"; then rmdir "$d"; fi
      """)
  }
}
