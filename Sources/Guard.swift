import Foundation
import os

@main final class Guard {
  let fm = FileManager.default
  var fd: Int32 = -1
  var flags: UInt8 = 0
  var lastPing = ProcessInfo.processInfo.systemUptime
  var owned: Bool { fm.fileExists(atPath: Link.marker) }
  var reader: DispatchSourceRead?
  var watch: DispatchSourceProcess?
  lazy var events = Events { self.evaluate() }
  var listenerSource: DispatchSourceRead?
  var generation = 0
  let log = Logger(subsystem: "local.lidflow.guard", category: "session")
  static func main() {
    guard geteuid() == 0, CommandLine.arguments.count == 3,
      CommandLine.arguments[0] == Link.dir + "/guard",
      let uid = uid_t(CommandLine.arguments[1]), uid > 0,
      CommandLine.arguments[2].count == 40
    else { exit(2) }
    Guard().run(uid, CommandLine.arguments[2])
  }
  func run(_ uid: uid_t, _ identity: String) -> Never {
    // Never resume a previous power policy after a crash or reboot.
    restore()
    unlink(Link.path)
    let listener = Link.socketFD(server: true)
    guard listener >= 0, listen(listener, 4) == 0, chown(Link.path, uid, 0) == 0,
      chmod(Link.path, 0o600) == 0, fcntl(listener, F_SETFL, O_NONBLOCK) == 0, events.start()
    else { exit(1) }
    signal(SIGPIPE, SIG_IGN)
    let incoming = DispatchSource.makeReadSource(fileDescriptor: listener, queue: .main)
    incoming.setEventHandler {
      let client = accept(listener, nil, nil)
      guard client >= 0 else { return }
      guard self.fd < 0, let peer = Link.peer(client), peer.0 == uid, peer.1 > 1,
        Link.identity(client) == identity
      else {
        self.log.error("Rejected client")
        close(client)
        return
      }
      self.attach(client, peer.1)
    }
    listenerSource = incoming
    incoming.resume()
    RunLoop.main.run()
    exit(1)
  }
  var watchdog: Timer?
  func attach(_ client: Int32, _ pid: pid_t) {
    generation += 1
    let session = generation
    fd = client
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    lastPing = ProcessInfo.processInfo.systemUptime
    let process = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
    process.setEventHandler { if self.generation == session { self.finish("client exit") } }
    watch = process
    process.resume()
    let read = DispatchSource.makeReadSource(fileDescriptor: client, queue: .main)
    read.setEventHandler {
      guard self.generation == session else { return }
      var byte: UInt8 = 0
      guard Darwin.read(client, &byte, 1) == 1, byte == 0 || (5...95).contains(byte & 127) else {
        self.finish("connection closed")
        return
      }
      self.lastPing = ProcessInfo.processInfo.systemUptime
      if byte == 0 { self.budget = Policy.RepairBudget() }
      self.flags = byte
      self.evaluate(reply: true)
    }
    read.setCancelHandler { close(client) }
    reader = read
    read.resume()
    watchdog = Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
      guard self.generation == session else { return }
      if ProcessInfo.processInfo.systemUptime - self.lastPing > 45 {
        self.finish("heartbeat timeout")
        return
      }
      self.evaluate()
    }
  }
  @discardableResult func command(_ args: [String], _ path: String = "/usr/bin/pmset") -> String? {
    let task = Process()
    let pipe = Pipe()
    task.executableURL = URL(fileURLWithPath: path)
    task.arguments = args
    task.standardOutput = pipe
    task.environment = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin", "LC_ALL": "C"]
    let done = DispatchSemaphore(value: 0)
    task.terminationHandler = { _ in done.signal() }
    do { try task.run() } catch { return nil }
    if done.wait(timeout: .now() + 10) != .success {
      if task.isRunning { kill(task.processIdentifier, SIGKILL) }
      return nil
    }
    guard task.terminationStatus == 0 else { return nil }
    return String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
  }
  func confirmed(_ value: Bool, attempts: Int = 22) -> Bool {
    var hits = 0
    for _ in 0..<attempts {
      usleep(120000)
      let settings = command(["-g"]) ?? ""
      let matches = settings.split(separator: "\n").contains {
        let parts = $0.split(whereSeparator: { $0.isWhitespace })
        return parts.count == 2 && parts[0] == "SleepDisabled" && parts[1] == (value ? "1" : "0")
      }
      hits = matches && Power().disabled == value ? hits + 1 : 0
      if hits >= 3 { return true }
    }
    return false
  }
  func restore() {
    guard owned else { return }
    // Never skip the write on a stale read immediately after an enable.
    guard command(["-a", "disablesleep", "0"]) != nil, confirmed(false) else { exit(1) }
    if Power().lid == true, let info = command(["SPDisplaysDataType"], "/usr/sbin/system_profiler"),
      info.components(separatedBy: "Resolution:").count == 2,
      info.contains("Connection Type: Internal"),
      Power().lid == true, Power().disabled == false
    {
      command(["sleepnow"])
    }
    if unlink(Link.marker) != 0 { exit(1) }
  }
  func finish(_ reason: String) {
    log.notice("Restoring session: \(reason, privacy: .public)")
    generation += 1
    budget = Policy.RepairBudget()
    flags = 0
    previous = 255
    fd = -1
    watchdog?.invalidate()
    watchdog = nil
    watch?.cancel()
    watch = nil
    reader?.cancel()
    reader = nil
    restore()
  }
  var budget = Policy.RepairBudget()
  var previous: UInt8 = 255
  func requested(_ p: Power) -> Bool {
    Policy.target(
      enabled: flags != 0, acOnly: flags & 128 != 0, protect: true, ac: p.ac, percent: p.percent,
      threshold: Int(flags & 127))
  }
  func halt(_ reason: String, status: UInt8 = 5) {
    _ = Link.send(fd, status)
    finish(reason)
  }
  func repairReset() -> Bool {
    // Confirm independently. Never overwrite a conflicting "on" value or repeatedly fight an external writer.
    if confirmed(true, attempts: 4) { return true }
    guard confirmed(false, attempts: 6) else {
      if confirmed(true, attempts: 4) { return true }
      halt("inconsistent power readings")
      return false
    }
    let now = Power()
    guard requested(now) else {
      restore()
      return false
    }
    // Check for queued stop/exit while synchronous verification ran.
    var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
    if poll(&event, 1, 0) != 0 { return false }
    guard
      budget.consider(
        owned: owned, confirmedOff: now.disabled == false, lidOpen: now.lid == false,
        wanted: requested(now), live: ProcessInfo.processInfo.systemUptime - lastPing <= 45)
    else {
      halt("sleep policy reset; repair blocked or already used", status: 4)
      return false
    }
    guard command(["-a", "disablesleep", "1"]) != nil, confirmed(true) else {
      halt("unable to confirm repair")
      return false
    }
    log.notice("Confirmed external sleep policy reset; restored active session once")
    return true
  }
  func evaluate(reply: Bool = false) {
    guard fd >= 0 else { return }
    var p = Power()
    if p.disabled == nil {
      for _ in 0..<3 {
        usleep(100000)
        p = Power()
        if p.disabled != nil { break }
      }
    }
    let wanted = requested(p)
    let action = Policy.action(owned: owned, disabled: p.disabled, wanted: wanted)
    var status: UInt8 = 0
    switch action {
    case .enable:
      guard p.lid == false else {
        status = 2
        break
      }
      guard confirmed(false), Power().lid == false else {
        halt("initial state unavailable")
        return
      }
      let file = open(Link.marker, O_CREAT | O_EXCL | O_WRONLY, 0o600)
      guard file >= 0 else {
        halt("failed to create recovery record")
        return
      }
      let ok = fsync(file) == 0
      close(file)
      sync()
      guard ok, Power().disabled == false, Power().lid == false,
        command(["-a", "disablesleep", "1"]) != nil, confirmed(true)
      else {
        halt("enable verification failed")
        return
      }
      status = 1
    case .recheck:
      if repairReset() { status = 1 }
      if fd < 0 { return }
    case .stop:
      halt("power state unavailable")
      return
    case .conflict: status = 3
    case .restore: restore()
    case .keep: status = owned ? 1 : 0
    }
    if reply || status != previous {
      if previous != status {
        log.notice(
          "Guard status \(status, privacy: .public), flags \(self.flags, privacy: .public)")
      }
      previous = status
      if !Link.send(fd, status) {
        finish("socket response failed")
        return
      }
    }
  }
}
