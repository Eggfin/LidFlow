import Foundation
import IOKit
import IOKit.ps
import Security

enum Policy {
  static func target(
    enabled: Bool, acOnly: Bool, protect: Bool, ac: Bool?, percent: Int?, threshold: Int = 20
  ) -> Bool {
    guard enabled, let percent, (0...100).contains(percent) else { return false }
    return (!acOnly || ac == true) && percent > (protect ? min(95, max(5, threshold)) : 5)
  }
  // One atomic byte: 0 = normal, 5...95 = cutoff, high bit = AC only.
  static func request(enabled: Bool, acOnly: Bool, protect: Bool, threshold: Int) -> UInt8 {
    guard enabled else { return 0 }
    return UInt8(protect ? min(95, max(5, threshold)) : 5) | (acOnly ? 128 : 0)
  }
  static func action(owned: Bool, disabled: Bool?, wanted: Bool) -> Action {
    if owned && !wanted { return .restore }
    guard let disabled else { return .stop }
    if owned && !disabled { return .recheck }
    if !owned && disabled { return .conflict }
    return wanted && !owned ? .enable : .keep
  }
  enum Action { case restore, stop, conflict, enable, keep, recheck }

  // A new explicit activation gets one repair. Heartbeats and setting changes do not replenish it.
  struct RepairBudget {
    private(set) var used = false
    mutating func consider(owned: Bool, confirmedOff: Bool, lidOpen: Bool, wanted: Bool, live: Bool)
      -> Bool
    {
      guard !used, owned, confirmedOff, lidOpen, wanted, live else { return false }
      used = true
      return true
    }
  }
}

struct Power {
  let lid: Bool?, disabled: Bool?, ac: Bool?, percent: Int?
  init() {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    let battery = IOServiceGetMatchingService(
      kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
    func read(_ service: io_service_t, _ key: String) -> Any? {
      guard service != 0 else { return nil }
      return IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?
        .takeRetainedValue()
    }
    lid = read(root, "AppleClamshellState") as? Bool
    disabled = read(root, "SleepDisabled") as? Bool
    ac = read(battery, "ExternalConnected") as? Bool
    percent = read(battery, "CurrentCapacity") as? Int
    if root != 0 { IOObjectRelease(root) }
    if battery != 0 { IOObjectRelease(battery) }
  }
}

final class Events {
  let port = IONotificationPortCreate(kIOMainPortDefault)
  var token: io_object_t = 0
  let update: () -> Void
  init(_ update: @escaping () -> Void) { self.update = update }
  func start() -> Bool {
    let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard root != 0, let port else { return false }
    defer { IOObjectRelease(root) }
    let ref = Unmanaged.passUnretained(self).toOpaque()
    IONotificationPortSetDispatchQueue(port, .main)
    guard
      IOServiceAddInterestNotification(
        port, root, kIOGeneralInterest,
        { ptr, _, _, _ in
          Unmanaged<Events>.fromOpaque(ptr!).takeUnretainedValue().update()
        }, ref, &token) == KERN_SUCCESS,
      let ps = IOPSNotificationCreateRunLoopSource(
        { ptr in
          Unmanaged<Events>.fromOpaque(ptr!).takeUnretainedValue().update()
        }, ref)?.takeRetainedValue()
    else { return false }
    CFRunLoopAddSource(CFRunLoopGetMain(), ps, .commonModes)
    return true
  }
}

enum Link {
  // Bind the privileged connection to the approved build, not just a process name.
  static func identity(_ socket: Int32? = nil) -> String? {
    var code: SecCode?
    if let socket {
      var token = audit_token_t()
      var size = socklen_t(MemoryLayout.size(ofValue: token))
      guard getsockopt(socket, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0,
        Int(size) == MemoryLayout.size(ofValue: token)
      else { return nil }
      let attributes =
        [kSecGuestAttributeAudit: Data(bytes: &token, count: Int(size))] as CFDictionary
      guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess else {
        return nil
      }
    } else {
      guard SecCodeCopySelf([], &code) == errSecSuccess else { return nil }
    }
    var info: CFDictionary?
    var disk: SecStaticCode?
    guard let code, SecCodeCheckValidity(code, [], nil) == errSecSuccess,
      SecCodeCopyStaticCode(code, [], &disk) == errSecSuccess, let disk,
      SecCodeCopySigningInformation(disk, [], &info) == errSecSuccess,
      let dict = info as? [String: Any],
      dict[kSecCodeInfoIdentifier as String] as? String == "local.lidflow.app",
      let hash = dict[kSecCodeInfoUnique as String] as? Data, hash.count == 20
    else { return nil }
    return hash.map { String(format: "%02x", $0) }.joined()
  }
  static let label = "local.lidflow.guard"
  static let dir = "/private/var/db/" + label
  static let plist = "/Library/LaunchDaemons/" + label + ".plist"
  static let path = dir + "/control"
  static let marker = dir + "/original-0"
  static func socketFD(server: Bool) -> Int32 {
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else { return -1 }
    var one: Int32 = 1
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, 4)
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    var address = sockaddr_un()
    address.sun_family = sa_family_t(AF_UNIX)
    address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
    let length = socklen_t(address.sun_len)
    let result = withUnsafePointer(to: &address) { p in
      p.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        server ? bind(fd, $0, length) : connect(fd, $0, length)
      }
    }
    if result != 0 {
      close(fd)
      return -1
    }
    return fd
  }
  static func send(_ fd: Int32, _ code: UInt8) -> Bool {
    var c = code
    return Darwin.send(fd, &c, 1, MSG_DONTWAIT) == 1
  }
  static func peer(_ fd: Int32) -> (uid_t, pid_t)? {
    var uid: uid_t = 0
    var gid: gid_t = 0
    var pid: pid_t = 0
    var size = socklen_t(MemoryLayout<pid_t>.size)
    guard getpeereid(fd, &uid, &gid) == 0,
      getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0
    else { return nil }
    return (uid, pid)
  }
}
