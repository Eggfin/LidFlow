import Foundation

@main final class Guard {
  let fm = FileManager.default
  var fd: Int32 = -1
  var flags: UInt8 = 0
  var lastPing = ProcessInfo.processInfo.systemUptime
  var owned: Bool { fm.fileExists(atPath: Link.marker) }
  var reader: DispatchSourceRead?
  var watch: DispatchSourceProcess?
  lazy var events = Events { self.evaluate() }
  static func main() {
    guard geteuid() == 0, CommandLine.arguments.count == 3,
      CommandLine.arguments[0] == Link.dir + "/guard",
      let uid = uid_t(CommandLine.arguments[1]), uid > 0,
      let pid = pid_t(CommandLine.arguments[2]), pid > 1
    else { exit(2) }
    Guard().run(uid, pid)
  }
  func run(_ uid: uid_t, _ pid: pid_t) -> Never {
    // A one-use ticket in /var/run cannot authorize a later boot or a relaunch.
    guard unlink("/private/var/run/local.lidflow.ticket") == 0, !owned else { finish() }
    let listener = Link.socketFD(server: true)
    guard listener >= 0, listen(listener, 1) == 0, chown(Link.path, uid, 0) == 0,
      chmod(Link.path, 0o600) == 0
    else { finish() }
    var item = pollfd(fd: listener, events: Int16(POLLIN), revents: 0)
    guard poll(&item, 1, 20000) > 0 else { finish() }
    fd = accept(listener, nil, nil)
    close(listener)
    guard fd >= 0, let peer = Link.peer(fd), peer.0 == uid, peer.1 == pid else { finish() }
    _ = fcntl(fd, F_SETFD, FD_CLOEXEC)
    signal(SIGPIPE, SIG_IGN)
    let process = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
    process.setEventHandler { self.finish() }
    watch = process
    process.resume()
    let read = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
    read.setEventHandler {
      var byte: UInt8 = 0
      guard Darwin.read(self.fd, &byte, 1) == 1, byte <= 7 else { self.finish() }
      self.lastPing = ProcessInfo.processInfo.systemUptime
      self.flags = byte
      self.evaluate(reply: true)
    }
    reader = read
    guard events.start() else { finish() }
    lastPing = ProcessInfo.processInfo.systemUptime
    read.resume()
    Timer.scheduledTimer(withTimeInterval: 10, repeats: true) { _ in
      if ProcessInfo.processInfo.systemUptime - self.lastPing > 45 { self.finish() }
      self.evaluate()
    }
    RunLoop.main.run()
    finish()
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
  func confirmed(_ value: Bool) -> Bool {
    var hits = 0
    for _ in 0..<22 {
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
  func finish() -> Never {
    restore()
    if fd >= 0 { close(fd) }
    unlink(Link.path)
    unlink("/private/var/run/local.lidflow.ticket")
    if unlink(Link.plist) != 0 && errno != ENOENT { exit(1) }
    unlink(Link.dir + "/guard")
    rmdir(Link.dir)
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/bin/launchctl")
    task.arguments = ["bootout", "system/" + Link.label]
    do {
      try task.run()
      task.waitUntilExit()
    } catch { exit(0) }
    exit(0)
  }
  var previous: UInt8 = 255
  func evaluate(reply: Bool = false) {
    let p = Power()
    let wanted = Policy.target(
      enabled: flags & 1 != 0, acOnly: flags & 2 != 0, protect: flags & 4 != 0, ac: p.ac,
      percent: p.percent)
    let action = Policy.action(owned: owned, disabled: p.disabled, wanted: wanted)
    var status: UInt8 = 0
    switch action {
    case .enable:
      guard p.lid == false else {
        status = 2
        break
      }
      guard confirmed(false), Power().lid == false else { finish() }
      let file = open(Link.marker, O_CREAT | O_EXCL | O_WRONLY, 0o600)
      guard file >= 0 else { finish() }
      let ok = fsync(file) == 0
      close(file)
      sync()
      guard ok, Power().disabled == false, Power().lid == false,
        command(["-a", "disablesleep", "1"]) != nil, confirmed(true)
      else { finish() }
      status = 1
    case .stop: finish()
    case .conflict: status = 3
    case .restore: restore()
    case .keep: status = owned ? 1 : 0
    }
    if reply || status != previous {
      previous = status
      if !Link.send(fd, status) { finish() }
    }
  }
}
