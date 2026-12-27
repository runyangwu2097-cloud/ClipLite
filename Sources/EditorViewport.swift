import AppKit

// Strokes live in a fixed image coordinate system. Only the display and
// pointer input pass through this transform, never the export path.
struct EditorViewport {
  let clip: CGRect
  let size: CGSize
  private(set) var scale: CGFloat = 1
  private(set) var origin = CGPoint.zero
  var fit: CGFloat { min(clip.width / size.width, clip.height / size.height) }
  var frame: CGRect {
    CGRect(origin: origin, size: CGSize(width: size.width * scale, height: size.height * scale))
  }

  init(bounds: CGRect, size: CGSize) {
    self.size = size
    clip = bounds.insetBy(dx: 28, dy: 50).offsetBy(dx: 0, dy: 18)
    scale = min(clip.width / size.width, 3)
    origin.y = clip.maxY - size.height * scale
    clamp()
  }

  func point(_ p: CGPoint) -> CGPoint {
    CGPoint(x: (p.x - origin.x) / scale, y: (p.y - origin.y) / scale)
  }

  mutating func zoom(_ value: CGFloat, around anchor: CGPoint) {
    let fixed = point(anchor)
    scale = min(max(fit, 8), max(min(fit, 1), value))
    origin = CGPoint(x: anchor.x - fixed.x * scale, y: anchor.y - fixed.y * scale)
    clamp()
  }

  mutating func scroll(_ dx: CGFloat, _ dy: CGFloat) {
    origin.x += dx
    origin.y += dy
    clamp()
  }

  private mutating func clamp() {
    let w = frame.width, h = frame.height
    origin.x = w <= clip.width ? clip.midX - w / 2 : max(clip.maxX - w, min(clip.minX, origin.x))
    origin.y = h <= clip.height ? clip.midY - h / 2 : max(clip.maxY - h, min(clip.minY, origin.y))
  }
}

extension Canvas {
  func redrawEditor() {
    guard let viewport, let image = photo else { return }
    let percent = Int((viewport.scale * selection.width * (window?.backingScaleFactor ?? 1)
      / CGFloat(image.width) * 100).rounded())
    zoomLabel.stringValue = "\(max(1, percent))%"
    needsDisplay = true
  }

  func zoomEditor(_ action: Int, at p: CGPoint? = nil) {
    guard let view = viewport, !changing else { return }
    let anchor = p ?? CGPoint(x: view.clip.midX, y: view.clip.midY)
    let factor = action == 0 ? 0.75 : 4.0 / 3
    let scale = action == 2 ? view.fit : action == 3 ? view.clip.width / view.size.width : view.scale * factor
    viewport?.zoom(scale, around: anchor)
    redrawEditor()
  }

  override func scrollWheel(with event: NSEvent) {
    guard viewport != nil, !changing else { return }
    let unit: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 24
    viewport?.scroll(event.scrollingDeltaX * unit, -event.scrollingDeltaY * unit)
    redrawEditor()
  }

  override func magnify(with event: NSEvent) {
    guard let view = viewport, !changing else { return }
    let cursor = convert(event.locationInWindow, from: nil)
    viewport?.zoom(view.scale * (1 + event.magnification), around: cursor)
    redrawEditor()
  }
}
