import AppKit
import IOKit
import IOKit.ps
import CoreGraphics

func service(_ name:String) -> io_service_t {
    IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name))
}
func read(_ obj: io_service_t, _ key:String) -> Any? {
    guard obj != 0 else { return nil }
    return IORegistryEntryCreateCFProperty(obj,key as CFString,kCFAllocatorDefault,0)?.takeRetainedValue()
}
let root = service("IOPMrootDomain")
let backlight = service("AppleARMBacklight")
let display = CGMainDisplayID()
let port = IONotificationPortCreate(kIOMainPortDefault)!
var token:io_object_t = 0
var last = ""
var wasClosed = false
let testDisplaySleep = CommandLine.arguments.contains("--sleep-on-close")
func sleepInternalDisplay() {
    var count: UInt32 = 0
    guard CGGetOnlineDisplayList(0,nil,&count) == .success, count == 1,
          CGMainDisplayID() == display,
          read(root,"AppleClamshellState") as? Bool == true,
          read(root,"SleepDisabled") as? Bool == true,
          CGDisplayIsAsleep(display) == 0 else { return }
    let task = Process()
    task.executableURL = URL(fileURLWithPath:"/usr/bin/pmset")
    task.arguments = ["displaysleepnow"]
    task.terminationHandler = { p in print("display sleep exit",p.terminationStatus) }
    do { try task.run() } catch { print(error) }
}
func sample(_ event:String) {
    let lid = read(root,"AppleClamshellState") as? Bool
    if testDisplaySleep && lid == true && !wasClosed {
        wasClosed = true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3) { sleepInternalDisplay() }
    }
    if lid == false { wasClosed = false }
    let params = read(backlight,"IODisplayParameters") as? NSDictionary
    let nits = (params?["BrightnessMilliNits"] as? NSDictionary)?["value"] as? Int ?? -1
    let batt = service("AppleSmartBattery")
    let ac = read(batt,"ExternalConnected") as? Bool
    let pct = read(batt,"CurrentCapacity") as? Int ?? -1
    if batt != 0 { IOObjectRelease(batt) }
    let state = "closed=\(String(describing:lid)) asleep=\(CGDisplayIsAsleep(display)) active=\(CGDisplayIsActive(display)) mNits=\(nits) disabled=\(read(root,"SleepDisabled") ?? "?") AC=\(String(describing:ac))"
    if event == "interest" && last == state { return }
    last = state
    print(String(format:"%.3f %.3f", Date().timeIntervalSince1970,ProcessInfo.processInfo.systemUptime),event,state,"battery=\(pct)")
    fflush(stdout)
}
guard root != 0, CGDisplayIsBuiltin(display) != 0 else { exit(2) }
IONotificationPortSetDispatchQueue(port,.main)
guard IOServiceAddInterestNotification(port,root,kIOGeneralInterest,{ _,_,_,_ in sample("interest") },nil,&token) == KERN_SUCCESS else { exit(3) }
let nc = NSWorkspace.shared.notificationCenter
for n in [NSWorkspace.willSleepNotification,NSWorkspace.didWakeNotification,NSWorkspace.screensDidSleepNotification,NSWorkspace.screensDidWakeNotification] {
    nc.addObserver(forName:n,object:nil,queue:.main) { _ in sample(n.rawValue) }
}
let ps = IOPSNotificationCreateRunLoopSource({ _ in sample("power") },nil)!.takeRetainedValue()
CFRunLoopAddSource(CFRunLoopGetMain(),ps,.commonModes)
sample("start")
let deadline = Date().addingTimeInterval(1800)
Timer.scheduledTimer(withTimeInterval:2,repeats:true) { _ in
    sample("heartbeat")
    if Date() >= deadline { exit(0) }
}
RunLoop.main.run()
