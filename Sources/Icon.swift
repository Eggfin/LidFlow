// Build-time artwork. Coordinates use a 1024-point square.
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
func rgb(_ hex: Int) -> NSColor {
  NSColor(
    srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
    blue: CGFloat(hex & 255) / 255, alpha: 1)
}
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    let c = NSGraphicsContext.current!.cgContext
    c.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let tile = NSBezierPath(
      roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 190, yRadius: 190)
    c.saveGState()
    c.setShadow(
      offset: CGSize(width: 0, height: -12), blur: 24,
      color: NSColor.black.withAlphaComponent(0.24).cgColor)
    rgb(0x243491).setFill()
    tile.fill()
    c.restoreGState()
    NSGradient(colors: [rgb(0x6b88ff), rgb(0x3541bb), rgb(0x122052)])!.draw(in: tile, angle: -62)
    NSColor.white.withAlphaComponent(0.22).setStroke()
    tile.lineWidth = 4
    tile.stroke()
    let moon = NSBezierPath()
    moon.move(to: NSPoint(x: 543, y: 790))
    moon.curve(
      to: NSPoint(x: 707, y: 532), controlPoint1: NSPoint(x: 454, y: 662),
      controlPoint2: NSPoint(x: 557, y: 496))
    moon.curve(
      to: NSPoint(x: 543, y: 790), controlPoint1: NSPoint(x: 512, y: 315),
      controlPoint2: NSPoint(x: 252, y: 661))
    NSGradient(colors: [rgb(0x93f5fa), .white])!.draw(in: moon, angle: 90)
    let spark = NSBezierPath()
    spark.move(to: NSPoint(x: 670, y: 772))
    for (x, y) in [
      (689, 713), (746, 694), (689, 675), (670, 616), (651, 675), (594, 694), (651, 713),
    ] {
      spark.line(to: NSPoint(x: x, y: y))
    }
    spark.close()
    rgb(0xb6fbff).setFill()
    spark.fill()
    let lid = NSBezierPath()
    lid.move(to: NSPoint(x: 239, y: 506))
    lid.line(to: NSPoint(x: 781, y: 306))
    lid.line(to: NSPoint(x: 239, y: 306))
    lid.lineWidth = 56
    lid.lineCapStyle = .round
    lid.lineJoinStyle = .round
    NSColor.white.setStroke()
    lid.stroke()
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try! bitmap.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
