import AppKit
import ScreenCaptureKit

private func require(_ condition: Bool, _ message: String) throws {
  if !condition {
    print("failed: " + message)
    throw Failure.invalid
  }
}
func screenChecks() throws {
  try require(Language.resolve(.system, preferred: ["zh-Hans-CN"]) == .chinese, "system Chinese")
  try require(Language.resolve(.system, preferred: ["fr-FR", "zh-Hans"]) == .english, "fallback")
  try require(Language.resolve(.english, preferred: ["zh-CN"]) == .english, "manual override")
  try require(Language.resolve(.chinese, preferred: ["en-US"]) == .chinese, "manual Chinese")
  var access = ScreenAccess()
  let refusal = NSError(domain: SCStreamError.errorDomain, code: SCStreamError.Code.userDeclined.rawValue)
  try require(access.response(to: CaptureFailure.unavailable) == .failed && !access.denied, "display missing")
  try require(access.response(to: refusal) == .explain, "first denial")
  try require(access.response(to: refusal) == .reminder, "no repeated alert")
  try require(access.response(to: CaptureFailure.invalid) == .failed, "unrelated failure after denial")
  let items = app.status.menu!.items.filter { !$0.isSeparatorItem }
  try require(items.count == 8 && items.allSatisfy { $0.image != nil }, "menu images")
  try require(items[2].keyEquivalent == "a" && items[3].keyEquivalent == "x"
    && items[2...3].allSatisfy { $0.keyEquivalentModifierMask == [.command, .control] }, "capture keys")
  let session = CaptureSession()
  let strip = session.scrollToolbar()
  try require(strip.fittingSize.width < 640, "scroll toolbar")
  for key in ["自动滚动需辅助功能权限，可手动滚动", "已暂停，请返回原窗口或点完成",
              "画面未变化，可点完成", "画面尺寸变化，请完成或取消", "无法自动滚动，请手动操作"] {
    session.state.stringValue = L(key)
    try require(session.state.intrinsicContentSize.width <= 270, "scroll status " + key)
  }
  let w = 960
  let h = 1600
  let ctx = CGContext(
    data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
  ctx.setFillColor(NSColor.white.cgColor)
  ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
  for i in 0..<60 {
    let y = Double(i) * 27
    ctx.setFillColor(
      CGColor(red: 0.1, green: CGFloat(i % 7) / 12, blue: CGFloat(i % 11) / 13, alpha: 1))
    ctx.fill(CGRect(x: 80, y: y, width: Double((i * 51) % 670) + 40, height: 13))
  }
  let page = ctx.makeImage()!
  func slice(_ y: Int) -> CGImage { page.cropping(to: CGRect(x: 0, y: y, width: w, height: 500))! }
  let builder = try ScrollImage(slice(0))
  try require(try builder.append(slice(0)) == .same, "duplicate")
  try require(try builder.append(slice(810)) == .unmatched, "gap")
  var y = 0
  for delta in [160, 189, 120, 300, 331] {
    y += delta
    try require(try builder.append(slice(y)) == .added(delta), "shift \(delta)")
  }
  let miniature = builder.miniature()
  try require(
    miniature != nil && miniature!.width <= 112 && miniature!.height <= 260, "bounded preview")
  let joined = try builder.render()
  try require(joined.height == h && joined.width == w, "size")
  try require(
    (joined.dataProvider!.data! as Data) == (page.dataProvider!.data! as Data), "all pixels")
  let p = CapturePanel(
    contentRect: CGRect(x: 0, y: 0, width: 960, height: 640), styleMask: .borderless,
    backing: .buffered, defer: false)
  p.isReleasedWhenClosed = false
  let c = Canvas(frame: CGRect(x: 0, y: 0, width: 960, height: 640))
  p.contentView = c
  p.orderFrontRegardless()
  for long in [true, false] {
    c.longMode = long
    c.setPhoto(slice(0))
    p.displayIfNeeded()
    let hint = c.prompt
    try require(c.bounds.contains(hint.frame) && abs(hint.frame.midX - c.bounds.midX) <= 0.5,
                "hint centered")
    try require(hint.arrangedSubviews.allSatisfy { abs($0.frame.midY - hint.bounds.midY) <= 1 },
                "hint alignment")
    let snap = hint.bitmapImageRepForCachingDisplay(in: hint.bounds)!
    hint.cacheDisplay(in: hint.bounds, to: snap)
    try snap.representation(using: .png, properties: [:])!.write(
      to: root.appendingPathComponent(long ? "long-hint.png" : "hint.png"))
  }
  c.selection = CGRect(x: 80, y: 120, width: 800, height: 440)
  c.setPhoto(page.cropping(to: CGRect(x: 0, y: 0, width: 960, height: 640))!)
  c.marks = [
    Stroke(
      tool: .box, color: .systemRed, weight: 3,
      points: [CGPoint(x: 165, y: 344), CGPoint(x: 468, y: 420)]),
    Stroke(
      tool: .arrow, color: .systemRed, weight: 4,
      points: [CGPoint(x: 730, y: 500), CGPoint(x: 490, y: 399)]),
  ]
  c.tool = .arrow
  c.updateTools()
  p.orderFrontRegardless()
  p.displayIfNeeded()
  let rep = c.bitmapImageRepForCachingDisplay(in: c.bounds)!
  c.cacheDisplay(in: c.bounds, to: rep)
  try rep.representation(using: .png, properties: [:])!.write(
    to: root.appendingPathComponent("canvas.png"))
  try require(c.prompt.superview == nil, "hint removed")
  try require(c.bar.frame.width > 570 && c.bounds.contains(c.bar.frame), "toolbar")
  try require(c.output()?.width == 800 && c.output()?.height == 440, "output")
  let marked = c.output()!
  try require(
    (marked.dataProvider!.data! as Data) != (c.crop()!.dataProvider!.data! as Data),
    "marks exported")
  c.undoMark(false)
  try require(c.marks.count == 1, "undo")
  c.undoMark(true)
  try require(c.marks.count == 2, "redo")
  c.setPhoto(joined, editor: true)
  try require(c.output()?.height == 1600, "long export")
  p.close()
}
