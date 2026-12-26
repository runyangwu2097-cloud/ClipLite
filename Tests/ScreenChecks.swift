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
  try require(items.count == 9 && items.allSatisfy { $0.image != nil }, "menu images")
  try require(app.shortcuts.items == [items[0], items[2], items[3]], "shortcut menu mapping")
  let factory = UserDefaults(suiteName: UUID().uuidString)!
  try require(Shortcut.load(factory).compactMap { $0?.title } == ["⇧⌘C", "⌃⌘A", "⌃⌘X"], "defaults")
  factory.set(2, forKey: "shortcut")
  try require(Shortcut.load(factory)[0]?.title == "⇧⌘B", "migration")
  factory.removeObject(forKey: "shortcut")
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
  func sticky(_ offset: Int) -> CGImage {
    let context = CGContext(data: nil, width: w, height: 500, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(slice(offset), in: CGRect(x: 0, y: 0, width: w, height: 500))
    context.setFillColor(NSColor.black.cgColor)
    for y in [0, 450] { context.fill(CGRect(x: 0, y: y, width: w, height: 50)) }
    return context.makeImage()!
  }
  let fixed = try ScrollImage(sticky(0))
  for i in 1...5 {
    try require(try fixed.append(sticky(i * 110)) == .added(110), "sticky bars")
  }
  for offset in [120, 40, 305, 510, 0, 320, 550, 100, 550] {
    let result = try fixed.append(sticky(offset))
    try require((result == .revisited || result == .same) && fixed.rows == 1050, "sticky revisit")
  }
  let stitched = try fixed.render()
  let interior = CGRect(x: 0, y: 50, width: w, height: 950)
  func bytes(_ image: CGImage) -> Data {
    let context = CGContext(data: nil, width: w, height: 950, bitsPerComponent: 8, bytesPerRow: w*4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!,
      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.draw(image.cropping(to: interior)!, in: CGRect(x: 0, y: 0, width: w, height: 950))
    return Data(bytes: context.data!, count: w*4*950)
  }
  try require(bytes(stitched) == bytes(page), "no repeated footer")
  let overlay = ScrollGuide(frame: CGRect(x: 0, y: 0, width: 960, height: 640))
  overlay.area = overlay.bounds
  overlay.toolbar = CGRect(x: 360, y: 580, width: 600, height: 60)
  let box = overlay.previewFrame(for: fixed.miniature()!)
  try require(overlay.bounds.contains(box) && !overlay.toolbar.intersects(box), "full-width preview")
  let builder = try ScrollImage(slice(0))
  try require(try builder.append(slice(0)) == .same, "duplicate")
  try require(try builder.append(slice(810)) == .unmatched, "gap")
  var y = 0
  for delta in [160, 189, 120, 300, 331] {
    y += delta
    try require(try builder.append(slice(y)) == .added(delta), "shift \(delta)")
  }
  for offset in [0, 230, 480, 20, 340, 1090, 830, 1100] {
    let result = try builder.append(slice(offset))
    try require((result == .revisited || result == .same) && builder.rows == h, "revisit at \(offset)")
  }
  let backtrack = try ScrollImage(slice(0))
  for offset in [200, 400, 600, 290, 10, 270, 470, 590, 660, 410, 680] {
    let extra = max(0, offset + 500 - backtrack.rows)
    let result = try backtrack.append(slice(offset))
    try require(result == (extra > 0 ? .added(extra) : .revisited), "frontier at \(offset)")
  }
  try require(backtrack.rows == 1180, "only new rows appended")
  // Start mid-page, cross the starting position repeatedly, then grow both ends.
  let both = try ScrollImage(slice(500))
  var top = 500, bottom = 1000
  for offset in [670, 430, 200, 10, 180, 540, 660, 780, 950, 500, 0, 600, 1100, 100, 850] {
    let extra = max(0, top - offset) + max(0, offset + 500 - bottom)
    let result = try both.append(slice(offset))
    top = min(top, offset)
    bottom = max(bottom, offset + 500)
    try require(result == (extra > 0 ? .added(extra) : .revisited)
      && both.rows == bottom - top, "bidirectional offset \(offset)")
  }
  let full = try both.render()
  try require((full.dataProvider!.data! as Data) == (page.dataProvider!.data! as Data),
              "bidirectional pixel order")
  let pinned = try ScrollImage(sticky(330))
  for offset in [220, 110, 0, 330, 440, 550] { _ = try pinned.append(sticky(offset)) }
  let pinnedResult = try pinned.render()
  try require(pinnedResult.height == 1050 && bytes(pinnedResult) == bytes(page),
              "no repeated header or footer after reversal")
  let miniature = builder.miniature()
  try require(
    miniature != nil && miniature!.width <= 168 && miniature!.height <= 340, "bounded preview")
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
