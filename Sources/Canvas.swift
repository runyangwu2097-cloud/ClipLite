import AppKit

enum Ink: Int, CaseIterable {
  case move, box, oval, arrow, pen, highlight, mosaic, text, number, watermark
  var symbol: String {
    [
      "arrow.up.and.down.and.arrow.left.and.right", "rectangle", "oval", "arrow.up.right", "pencil",
      "highlighter", "checkerboard.rectangle", "textformat", "1.circle", "drop",
    ][rawValue]
  }
  var name: String { [L("调整选区"), L("矩形"), L("椭圆"), L("箭头"), L("画笔"), L("高亮"), L("马赛克"), L("文字"), L("序号"), L("水印")][rawValue] }
}

struct Stroke {
  var tool: Ink, color: NSColor, weight: CGFloat, points: [CGPoint], text = ""
  func paint(base: CGImage, in frame: CGRect) {
    guard let a = points.first, let b = points.last else { return }
    let r = CGRect(
      x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)
    ).intersection(frame)
    color.set()
    let path = NSBezierPath()
    path.lineWidth = weight
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    switch tool {
    case .move: break
    case .box, .oval:
      guard !r.isEmpty else { return }
      if tool == .box { path.appendRect(r) } else { path.appendOval(in: r) }
      path.stroke()
    case .arrow:
      path.move(to: a)
      path.line(to: b)
      let angle = atan2(b.y - a.y, b.x - a.x)
      for d in [-0.48, 0.48] {
        path.move(to: b)
        path.line(
          to: CGPoint(x: b.x - cos(angle + d) * weight * 5, y: b.y - sin(angle + d) * weight * 5))
      }
      path.stroke()
    case .pen:
      path.move(to: a)
      for p in points { path.line(to: p) }
      path.stroke()
    case .highlight:
      guard !r.isEmpty else { return }
      color.withAlphaComponent(0.35).setFill()
      r.fill()
    case .mosaic:
      guard r.width >= 1, r.height >= 1 else { return }
      let sx = CGFloat(base.width) / frame.width
      let sy = CGFloat(base.height) / frame.height
      let sourceRect = NSMakeRect(
        (r.minX - frame.minX) * sx, (frame.maxY - r.maxY) * sy, r.width * sx, r.height * sy
      ).integral
      guard let crop = base.cropping(to: sourceRect),
        let small = CGContext(
          data: nil, width: max(1, Int(r.width / (weight * 3))),
          height: max(1, Int(r.height / (weight * 3))), bitsPerComponent: 8, bytesPerRow: 0,
          space: CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return }
      small.interpolationQuality = .medium
      small.draw(crop, in: CGRect(x: 0, y: 0, width: small.width, height: small.height))
      if let pixels = small.makeImage(), let ctx = NSGraphicsContext.current?.cgContext {
        ctx.saveGState()
        ctx.interpolationQuality = .none
        ctx.draw(pixels, in: r)
        ctx.restoreGState()
      }
    case .text, .number, .watermark:
      let numbered = tool == .number
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 13 + weight * 2, weight: .semibold),
        .foregroundColor: numbered ? NSColor.white : color,
      ]
      if numbered {
        let size = (text as NSString).size(withAttributes: attrs)
        let radius = max(size.width, size.height) / 2 + 4
        NSBezierPath(ovalIn: NSMakeRect(a.x - radius, a.y - radius, 2 * radius, 2 * radius)).fill()
        (text as NSString).draw(
          at: CGPoint(x: a.x - size.width / 2, y: a.y - size.height / 2), withAttributes: attrs)
      } else if tool == .text {
        (text as NSString).draw(at: a, withAttributes: attrs)
      } else {
        let size = (text as NSString).size(withAttributes: attrs)
        var faded = attrs
        faded[.foregroundColor] = color.withAlphaComponent(0.3)
        for y in stride(from: frame.minY + 24, to: frame.maxY, by: 96) {
          for x in stride(from: frame.minX + 18, to: frame.maxX, by: max(150, size.width + 60)) {
            NSGraphicsContext.saveGraphicsState()
            let transform = NSAffineTransform()
            transform.translateX(by: x, yBy: y)
            transform.rotate(byDegrees: 24)
            transform.concat()
            (text as NSString).draw(at: .zero, withAttributes: faded)
            NSGraphicsContext.restoreGraphicsState()
          }
        }
      }
    }
  }
}

final class CapturePanel: NSPanel {
  override func resignKey() {
    (contentView as? Canvas)?.endPan()
    super.resignKey()
  }
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { app.shot?.cancel() }
}

final class Canvas: NSView {
  weak var session: CaptureSession?
  var photo: CGImage?
  var selection = CGRect.zero
  var longEditor = false
  var tool = Ink.move
  var ink = NSColor.systemRed
  var weight: CGFloat = 3
  var marks = [Stroke](), redo = [Stroke]()
  var longMode = false
  var bar = NSStackView()
  var prompt = CaptureHint()
  private var anchor = CGPoint.zero, previous = CGRect.zero, dragging = false, corner: CGPoint?
  private(set) var changing = false
  private var handMode = false
  private var panOrigin: CGPoint?
  var viewport: EditorViewport?
  let zoomLabel = NSTextField(labelWithString: "")
  override var acceptsFirstResponder: Bool { true }
  override func resetCursorRects() {
    addCursorRect(bounds, cursor: handMode ? .openHand : .crosshair)
    if !bar.isHidden { addCursorRect(bar.frame, cursor: .arrow) }
  }
  func setPhoto(_ image: CGImage, editor: Bool = false) {
    photo = image
    longEditor = editor
    marks = []
    redo = []
    viewport = nil
    endPan()
    if editor {
      let density = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 1
      selection = CGRect(x: 0, y: 0, width: CGFloat(image.width) / density,
                         height: CGFloat(image.height) / density)
      viewport = EditorViewport(bounds: bounds, size: selection.size)
      tool = .arrow
    }
    needsDisplay = true
    updateTools()
  }
  var imageRect: CGRect { longEditor ? selection : bounds }
  func crop() -> CGImage? {
    guard let photo, !selection.isEmpty else { return nil }
    if longEditor { return photo }
    let sx = CGFloat(photo.width) / bounds.width
    let sy = CGFloat(photo.height) / bounds.height
    return photo.cropping(
      to: CGRect(
        x: selection.minX * sx, y: (bounds.height - selection.maxY) * sy,
        width: selection.width * sx, height: selection.height * sy
      ).integral)
  }
  func output() -> CGImage? {
    guard let crop = crop() else { return nil }
    if marks.isEmpty { return crop }
    guard let photo,
      let ctx = CGContext(
        data: nil, width: crop.width, height: crop.height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    ctx.draw(crop, in: CGRect(x: 0, y: 0, width: crop.width, height: crop.height))
    ctx.scaleBy(
      x: CGFloat(crop.width) / selection.width, y: CGFloat(crop.height) / selection.height)
    ctx.translateBy(x: -selection.minX, y: -selection.minY)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    marks.forEach { $0.paint(base: photo, in: imageRect) }
    NSGraphicsContext.restoreGraphicsState()
    return ctx.makeImage()
  }
  override func draw(_ dirtyRect: NSRect) {
    guard let photo, let ctx = NSGraphicsContext.current?.cgContext else { return }
    NSColor.black.setFill()
    bounds.fill()
    if let view = viewport {
      ctx.saveGState()
      ctx.clip(to: view.clip)
      ctx.translateBy(x: view.origin.x, y: view.origin.y)
      ctx.scaleBy(x: view.scale, y: view.scale)
      ctx.clip(to: selection)
      ctx.draw(photo, in: selection)
      marks.forEach { $0.paint(base: photo, in: selection) }
      ctx.restoreGState()
      let size = "\(photo.width) × \(photo.height) px" as NSString
      size.draw(at: CGPoint(x: view.clip.minX, y: bounds.maxY - 24),
        withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
                         .foregroundColor: NSColor.white])
      let hint = L("按住空格拖动画布") as NSString
      let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.lightGray]
      hint.draw(at: CGPoint(x: view.clip.maxX - hint.size(withAttributes: attrs).width, y: bounds.maxY - 24),
                withAttributes: attrs)
      return
    }
    ctx.draw(photo, in: imageRect)
    let shade = NSBezierPath(rect: bounds)
    if !selection.isEmpty { shade.appendRect(selection) }
    shade.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(longEditor ? 0.82 : 0.44).setFill()
    shade.fill()
    if selection.isEmpty { return }
    ctx.saveGState()
    ctx.clip(to: selection)
    marks.forEach { $0.paint(base: photo, in: imageRect) }
    ctx.restoreGState()
    NSColor.systemCyan.setStroke()
    let line = NSBezierPath(rect: selection)
    line.lineWidth = 1.5
    line.stroke()
    if !longEditor && tool == .move && marks.isEmpty {
      for p in corners {
        NSColor.white.setFill()
        NSBezierPath(ovalIn: NSMakeRect(p.x - 4, p.y - 4, 8, 8)).fill()
      }
    }
    let scale = CGFloat(photo.width) / imageRect.width
    let size =
      "  \(Int((selection.width*scale).rounded())) × \(Int((selection.height*scale).rounded()))  "
    let attrs: [NSAttributedString.Key: Any] = [
      .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium),
      .foregroundColor: NSColor.white, .backgroundColor: NSColor.black.withAlphaComponent(0.7),
    ]
    (size as NSString).draw(
      at: CGPoint(
        x: min(selection.minX, bounds.width - 130), y: min(bounds.height - 25, selection.maxY + 6)),
      withAttributes: attrs)
  }
  var corners: [CGPoint] {
    [
      CGPoint(x: selection.minX, y: selection.minY), CGPoint(x: selection.maxX, y: selection.maxY),
      CGPoint(x: selection.minX, y: selection.maxY), CGPoint(x: selection.maxX, y: selection.minY),
    ]
  }
  func point(_ e: NSEvent) -> CGPoint {
    let p = convert(e.locationInWindow, from: nil)
    if let view = viewport { return view.point(p) }
    return CGPoint(x: max(0, min(bounds.width, p.x)), y: max(0, min(bounds.height, p.y)))
  }
  func endPan() {
    guard handMode || panOrigin != nil else { return }
    panOrigin = nil
    handMode = false
    window?.invalidateCursorRects(for: self)
  }
  override func keyUp(with e: NSEvent) {
    if e.keyCode == 49, longEditor { endPan(); return }
    super.keyUp(with: e)
  }
  override func mouseDown(with event: NSEvent) {
    if longEditor && handMode {
      panOrigin = event.locationInWindow
      NSCursor.closedHand.set()
      return
    }
    let p = point(event)
    if let view = viewport, !view.clip.contains(convert(event.locationInWindow, from: nil)) { return }
    anchor = p
    previous = selection
    corner = nil
    changing = false
    if !selection.isEmpty, tool != .move, selection.contains(p) {
      if event.clickCount == 2 && ![Ink.text, .watermark].contains(tool) { return }
      var mark = Stroke(tool: tool, color: ink, weight: weight, points: [p])
      if tool == .text || tool == .watermark {
        guard let text = session?.ask(tool.name) else { return }
        mark.text = text
      } else if tool == .number {
        mark.text = String(marks.filter { $0.tool == .number }.count + 1)
      }
      marks.append(mark)
      redo = []
      changing = true
      needsDisplay = true
      return
    }
    guard !longEditor else { return }
    if let handle = corners.first(where: { hypot($0.x - p.x, $0.y - p.y) < 9 }), !selection.isEmpty
    {
      corner = CGPoint(x: selection.midX * 2 - handle.x, y: selection.midY * 2 - handle.y)
    }
    dragging = corner == nil && selection.contains(p) && !selection.isEmpty
    if dragging && event.clickCount == 2 {
      session?.copy()
      return
    }
    if !marks.isEmpty && !dragging { return }
    if !dragging && corner == nil { selection = .zero }
    bar.isHidden = true
    prompt.isHidden = true
    needsDisplay = true
  }
  override func mouseDragged(with event: NSEvent) {
    if let last = panOrigin {
      let p = event.locationInWindow
      viewport?.scroll(p.x - last.x, p.y - last.y)
      panOrigin = p
      redrawEditor()
      return
    }
    let p = point(event)
    if changing {
      guard let i = marks.indices.last else { return }
      if tool == .pen {
        marks[i].points.append(p)
      } else if ![Ink.text, .number, .watermark].contains(tool) {
        marks[i].points = [anchor, p]
      }
    } else if !longEditor && marks.isEmpty {
      if dragging {
        selection.origin = CGPoint(
          x: min(bounds.width - selection.width, max(0, previous.minX + p.x - anchor.x)),
          y: min(bounds.height - selection.height, max(0, previous.minY + p.y - anchor.y)))
      } else {
        let start = corner ?? anchor
        selection = CGRect(
          x: min(p.x, start.x), y: min(p.y, start.y), width: abs(start.x - p.x),
          height: abs(start.y - p.y)
        ).integral.intersection(bounds)
      }
    }
    needsDisplay = true
  }
  override func mouseUp(with event: NSEvent) {
    if panOrigin != nil {
      panOrigin = nil
      NSCursor.openHand.set()
      return
    }
    if changing {
      if let mark = marks.last, mark.points.count == 1,
        ![Ink.text, .number, .watermark].contains(mark.tool)
      {
        marks.removeLast()
      }
      changing = false
      updateTools()
      return
    }
    guard !longEditor else { return }
    if selection.width < 4 || selection.height < 4 {
      selection = session?.source?.windows.first(where: { $0.contains(anchor) }) ?? bounds
    }
    selection = selection.integral.intersection(bounds)
    needsDisplay = true
    updateTools()
    if longMode {
      longMode = false
      session?.startScroll()
    }
  }
  override func rightMouseDown(with event: NSEvent) { session?.cancel() }
  override func keyDown(with e: NSEvent) {
    if longEditor, e.keyCode == 49, !changing {
      handMode = true
      window?.invalidateCursorRects(for: self)
      return
    }
    if longEditor, e.modifierFlags.contains(.command) {
      switch e.keyCode {
      case 27, 78: zoomEditor(0); return
      case 24, 69: zoomEditor(1); return
      case 29, 82: zoomEditor(2); return
      default: break
      }
    }
    if e.keyCode == 53 {
      session?.cancel()
      return
    }
    if e.keyCode == 36 || e.keyCode == 76 {
      if selection.isEmpty {
        selection = bounds
        updateTools()
        needsDisplay = true
      } else {
        session?.copy()
      }
      return
    }
    if e.modifierFlags.contains(.command) {
      switch e.charactersIgnoringModifiers?.lowercased() {
      case "z": undoMark(e.modifierFlags.contains(.shift))
      case "s": session?.save()
      case "c": session?.copy()
      case "a":
        if !longEditor && marks.isEmpty {
          selection = bounds
          updateTools()
          needsDisplay = true
        }
      default: break
      }
      return
    }
    if tool == .move && marks.isEmpty && !longEditor && !selection.isEmpty
      && (123...126).contains(e.keyCode)
    {
      let dx: CGFloat = e.keyCode == 123 ? -1 : e.keyCode == 124 ? 1 : 0
      let dy: CGFloat = e.keyCode == 125 ? -1 : e.keyCode == 126 ? 1 : 0
      let moved = selection.offsetBy(dx: dx, dy: dy)
      if bounds.contains(moved) {
        selection = moved
        needsDisplay = true
        updateTools()
      }
    }
  }
  func undoMark(_ forward: Bool) {
    if forward {
      if let m = redo.popLast() { marks.append(m) }
    } else if let m = marks.popLast() {
      redo.append(m)
    }
    needsDisplay = true
    updateTools()
  }
}
