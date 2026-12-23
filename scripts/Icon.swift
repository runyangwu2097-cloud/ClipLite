import AppKit

// Render at each backing scale so the clipboard outline stays crisp at Finder sizes.
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
for side in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = side * scale
    let rep = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    context.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let surface = NSBezierPath(
      roundedRect: NSMakeRect(98, 98, 828, 828), xRadius: 188, yRadius: 188)
    NSGradient(
      starting: NSColor(srgbRed: 0.15, green: 0.71, blue: 0.79, alpha: 1),
      ending: NSColor(srgbRed: 0.05, green: 0.23, blue: 0.53, alpha: 1))!.draw(
        in: surface, angle: -70)
    NSColor.white.setStroke()
    let board = NSBezierPath(roundedRect: NSMakeRect(301, 229, 422, 505), xRadius: 64, yRadius: 64)
    board.lineWidth = 50
    board.stroke()
    NSColor.white.setFill()
    NSBezierPath(roundedRect: NSMakeRect(395, 685, 234, 111), xRadius: 43, yRadius: 43).fill()
    for (y, width) in [(535, 247), (410, 158)] {
      NSBezierPath(
        roundedRect: NSMakeRect(389, CGFloat(y), CGFloat(width), 50), xRadius: 25, yRadius: 25
      ).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(side)x\(side)" + (scale == 2 ? "@2x" : "") + ".png"
    try rep.representation(using: .png, properties: [:])!.write(
      to: folder.appendingPathComponent(name))
  }
}
