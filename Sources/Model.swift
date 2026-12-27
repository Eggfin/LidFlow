import AppKit
import CoreGraphics
import ServiceManagement
import SwiftUI

final class Model: NSObject, ObservableObject, NSApplicationDelegate {
  @Published var enabled = false
  @Published var active = false
  @Published var busy = false
  @Published var note = ""
  @Published var ac = true
  @Published var percent = -1
  @Published var conflict = false
  @Published var compatible = false
  @Published var login = SMAppService.mainApp.status == .enabled
  @Published var acOnly = UserDefaults.standard.object(forKey: "acOnly") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(acOnly, forKey: "acOnly")
      send()
    }
  }
  @Published var protect = UserDefaults.standard.object(forKey: "protect") as? Bool ?? true {
    didSet {
      UserDefaults.standard.set(protect, forKey: "protect")
      send()
    }
  }
  @Published var threshold: Int = {
    let v = UserDefaults.standard.integer(forKey: "threshold")
    return (5...95).contains(v) ? v : 20
  }()
  {
    didSet {
      UserDefaults.standard.set(threshold, forKey: "threshold")
      send()
    }
  }
  var cutoff: Int { protect ? threshold : 5 }
  var activity: NSObjectProtocol?
  var retry: DispatchWorkItem?
  var title: String {
    if busy { return "正在处理授权" }
    if conflict { return "检测到其他禁睡设置" }
    if !compatible { return "请检查内置显示器与电源" }
    if !enabled { return active ? "正在恢复休眠" : "正常合盖休眠" }
    if percent <= cutoff { return "低电量保护中" }
    if acOnly && !ac { return "等待接入电源" }
    return active ? "后台运行已就绪" : "正在检查电源策略"
  }
  var detail: String {
    if conflict { return "保留现有策略，不接管其他工具" }
    if !compatible { return "后台模式仅支持单个内置显示器" }
    if !enabled { return "合盖后遵循 macOS 睡眠设置" }
    if acOnly && !ac || percent <= cutoff { return "当前合盖将按系统策略休眠" }
    return active ? "合盖自动熄屏，后台任务继续运行" : "请在就绪后合盖"
  }
  var fd: Int32 = -1
  var reader: DispatchSourceRead?
  var timer: Timer?
  var lastAck = 0.0
  var lastLid = false
  var monitorOK = false
  var window: NSWindow?
  lazy var events = Events { self.refresh() }
  func applicationDidFinishLaunching(_ notification: Notification) {
    NSApp.setActivationPolicy(.accessory)
    monitorOK = events.start()
    NotificationCenter.default.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { _ in self.refresh() }
    NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in
      self.login = SMAppService.mainApp.status == .enabled
      self.refresh()
    }
    refresh()
  }
  static func singleScreen() -> Bool {
    var count: UInt32 = 0
    return CGGetOnlineDisplayList(0, nil, &count) == .success && count == 1
      && CGDisplayIsBuiltin(CGMainDisplayID()) != 0
  }
  func refresh() {
    let p = Power()
    if percent != p.percent { percent = p.percent ?? -1 }
    if ac != p.ac { ac = p.ac ?? false }
    let ok =
      monitorOK && p.lid != nil && (!acOnly || p.ac != nil) && p.disabled != nil
      && (0...100).contains(percent)
      && Self.singleScreen()
    if compatible != ok { compatible = ok }
    if fd < 0 && conflict != (p.disabled == true) { conflict = p.disabled == true }
    if !ok && enabled && retry == nil {
      let check = DispatchWorkItem { [weak self] in
        guard let self else { return }
        self.refresh()
        self.retry = nil
        if !self.compatible && self.enabled { self.stop("无法确认内屏或电源状态，已请求恢复。") }
      }
      retry = check
      DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: check)
    }
    if ok {
      retry?.cancel()
      retry = nil
    }
    let closed = p.lid == true
    if closed && !lastLid && enabled {
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.dark() }
    }
    lastLid = closed
  }
  func dark() {
    let p = Power()
    guard enabled, p.lid == true, p.disabled == true, fd >= 0, Self.singleScreen(),
      FileManager.default.fileExists(atPath: Link.marker), CGDisplayIsAsleep(CGMainDisplayID()) == 0
    else { return }
    let task = Process()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
    task.arguments = ["displaysleepnow"]
    do { try task.run() } catch {
      stop("熄屏请求失败，已请求恢复。")
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
      if self.enabled && Power().lid == true && CGDisplayIsAsleep(CGMainDisplayID()) == 0 {
        self.stop("未能确认内屏休眠，已请求恢复。")
      }
    }
  }
  func begin() {
    refresh()
    guard !busy, !conflict, compatible, !enabled else { return }
    note = ""
    if fd >= 0 {
      enabled = true
      send()
      return
    }
    busy = true
    DispatchQueue.global().async {
      let ok = FileManager.default.fileExists(atPath: Link.plist) || Authorization.install()
      var socket: Int32 = -1
      if ok {
        for _ in 0..<60 {
          socket = Link.socketFD(server: false)
          if socket >= 0 { break }
          usleep(100000)
        }
      }
      let result = socket
      DispatchQueue.main.async { self.attach(result) }
    }
  }
  func attach(_ socket: Int32) {
    busy = false
    guard socket >= 0, Link.peer(socket)?.0 == 0 else {
      if socket >= 0 { close(socket) }
      note = "未获授权或守护进程未启动。若重复失败，请使用设置中的紧急恢复。"
      return
    }
    fd = socket
    lastAck = ProcessInfo.processInfo.systemUptime
    let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .main)
    source.setEventHandler {
      guard self.fd == socket else { return }
      var byte: UInt8 = 0
      guard Darwin.read(socket, &byte, 1) == 1, byte <= 5 else {
        self.lost()
        return
      }
      if byte == 4 || byte == 5 {
        self.disconnect()
        self.note = byte == 4 ? "禁睡设置再次被修改或无法安全恢复。请检查其他电源工具，再手动启用。" : "未能确认系统睡眠策略，已停止后台模式。请检查电源设置。"
        return
      }
      self.lastAck = ProcessInfo.processInfo.systemUptime
      if self.active != (byte == 1) { self.active = byte == 1 }
      if self.conflict != (byte == 3) { self.conflict = byte == 3 }
      if byte == 3 {
        self.stop("已保留其他工具的电源设置。")
        self.disconnect()
      }
    }
    source.setCancelHandler { close(socket) }
    reader = source
    source.resume()
    timer = Timer(timeInterval: 15, repeats: true) { _ in
      if ProcessInfo.processInfo.systemUptime - self.lastAck > 38 {
        self.lost()
      } else {
        self.refresh()
        self.send()
      }
    }
    RunLoop.main.add(timer!, forMode: .common)
    refresh()
    enabled = compatible && !conflict && Power().lid == false
    send()
  }
  func send() {
    guard fd >= 0 else { return }
    if enabled && activity == nil {
      activity = ProcessInfo.processInfo.beginActivity(
        options: .userInitiatedAllowingIdleSystemSleep, reason: "Monitor lid and power changes")
    } else if !enabled {
      endActivity()
    }
    let flags = Policy.request(
      enabled: enabled, acOnly: acOnly, protect: protect, threshold: threshold)
    if !Link.send(fd, flags) { lost() }
  }
  func stop(_ message: String = "") {
    enabled = false
    note = message
    send()
  }
  func endActivity() {
    if let activity { ProcessInfo.processInfo.endActivity(activity) }
    activity = nil
  }
  func disconnect() {
    endActivity()
    timer?.invalidate()
    timer = nil
    if fd >= 0 { shutdown(fd, SHUT_RDWR) }
    reader?.cancel()
    reader = nil
    fd = -1
    active = false
    enabled = false
  }
  func lost() {
    disconnect()
    note = "守护进程已断开。正在检查恢复状态。"
    DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
      if self.fd < 0 {
        self.refresh()
        self.note = Power().disabled == false ? "连接已断开，已恢复系统休眠。可重新启用后台模式。" : "请在设置中执行紧急恢复。"
      }
    }
  }
  func emergency() {
    guard !busy else { return }
    busy = true
    disconnect()
    DispatchQueue.global().async {
      let ok = Authorization.recover()
      DispatchQueue.main.async {
        self.busy = false
        self.refresh()
        self.note = ok ? "已清理 LidFlow 会话，保留其他工具的设置。" : "恢复未完成，请检查电源策略。"
      }
    }
  }
  func autostart(_ value: Bool) {
    do {
      if value {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
      if SMAppService.mainApp.status == .requiresApproval {
        SMAppService.openSystemSettingsLoginItems()
      }
      login = SMAppService.mainApp.status == .enabled
    } catch { note = "登录项设置失败。请将应用放入「应用程序」后重试。" }
  }
  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    if busy { return .terminateCancel }
    guard fd >= 0 else { return .terminateNow }
    disconnect()
    DispatchQueue.global().async {
      for _ in 0..<50 {
        if !FileManager.default.fileExists(atPath: Link.marker) { break }
        usleep(100000)
      }
      DispatchQueue.main.async { sender.reply(toApplicationShouldTerminate: true) }
    }
    return .terminateLater
  }
  func applicationWillTerminate(_ notification: Notification) { disconnect() }
  func settings() {
    if window == nil {
      let w = NSWindow(
        contentViewController: NSHostingController(rootView: Preferences(model: self)))
      w.title = "LidFlow 设置"
      w.styleMask = [.titled, .closable, .miniaturizable]
      w.isReleasedWhenClosed = false
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
}
