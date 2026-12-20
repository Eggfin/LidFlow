import SwiftUI

@main struct Preview {
  static func main() {
    _ = NSApplication.shared
    let m = Model()
    m.applicationDidFinishLaunching(
      Notification(name: NSApplication.didFinishLaunchingNotification))
    for dark in [false, true] {
      NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      let view = NSHostingView(
        rootView: Panel(model: m).background(Color(nsColor: .windowBackgroundColor)))
      let size = view.fittingSize
      let w = NSWindow(
        contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered,
        defer: false)
      w.contentView = view
      w.display()
      RunLoop.main.run(until: Date().addingTimeInterval(0.2))
      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
      view.cacheDisplay(in: view.bounds, to: rep)
      try! rep.representation(using: .png, properties: [:])!.write(
        to: URL(fileURLWithPath: "../../work/panel-\(dark).png"))
      m.active = true
      m.enabled = true
    }
  }
}
