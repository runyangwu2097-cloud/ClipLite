import AppKit

private final class CenteredClip: NSClipView {
  override func constrainBoundsRect(_ proposedBounds: NSRect) -> NSRect {
    var rect = super.constrainBoundsRect(proposedBounds)
    guard let doc = documentView else { return rect }
    if doc.frame.width < rect.width { rect.origin.x = (doc.frame.width - rect.width) / 2 }
    if doc.frame.height < rect.height { rect.origin.y = (doc.frame.height - rect.height) / 2 }
    return rect
  }
}

final class ImagePreview: NSView {
  let originalFrame: CGRect
  let viewport = NSScrollView()
  private let picture = NSImageView()
  private var fit: CGFloat = 1

  init(_ image: CGImage, panel: Panel) {
    originalFrame = panel.frame
    let screen = panel.screen?.visibleFrame ?? panel.frame
    let size = CGSize(width: floor(screen.width * 0.86), height: floor(screen.height * 0.88))
    super.init(frame: CGRect(origin: .zero, size: size))
    panel.setFrame(CGRect(x: floor(screen.midX - size.width / 2), y: floor(screen.midY - size.height / 2),
                          width: size.width, height: size.height), display: false)
    wantsLayer = true
    layer?.cornerRadius = 18
    layer?.masksToBounds = true
    let label = NSTextField(labelWithString: "\(image.width) × \(image.height) px")
    label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
    label.frame = NSMakeRect(20, size.height - 35, size.width - 220, 20)
    addSubview(label)
    let actions = [("minus.magnifyingglass", L("缩小")), ("plus.magnifyingglass", L("放大")),
                   ("arrow.up.left.and.arrow.down.right", L("适应窗口")), ("xmark", L("关闭预览"))]
    for (i, action) in actions.enumerated() {
      let button = NSButton(image: NSImage(systemSymbolName: action.0, accessibilityDescription: action.1)!,
                            target: self, action: #selector(adjust(_:)))
      button.tag = i
      button.isBordered = false
      button.toolTip = action.1
      button.frame = NSMakeRect(size.width - 172 + CGFloat(i * 40), size.height - 42, 32, 32)
      addSubview(button)
    }
    viewport.frame = bounds.insetBy(dx: 12, dy: 12)
    viewport.frame.size.height -= 40
    viewport.contentView = CenteredClip()
    viewport.drawsBackground = false
    viewport.hasVerticalScroller = true
    viewport.hasHorizontalScroller = true
    viewport.scrollerStyle = .overlay
    viewport.autohidesScrollers = true
    let scale = panel.backingScaleFactor
    picture.frame.size = NSSize(width: CGFloat(image.width) / scale, height: CGFloat(image.height) / scale)
    picture.image = NSImage(cgImage: image, size: picture.frame.size)
    picture.imageScaling = .scaleProportionallyUpOrDown
    viewport.documentView = picture
    viewport.allowsMagnification = true
    let widthScale = viewport.contentSize.width / picture.frame.width
    fit = min(widthScale, viewport.contentSize.height / picture.frame.height)
    viewport.minMagnification = min(fit, 1)
    viewport.maxMagnification = max(8, fit)
    addSubview(viewport)
    // Open tall screenshots at a readable width, starting at the top.
    let tall = image.height > image.width * 2
    viewport.magnification = min(3, tall ? widthScale : fit)
    let clip = viewport.contentView
    clip.scroll(to: CGPoint(x: 0, y: clip.isFlipped ? 0 : picture.frame.height - clip.bounds.height))
    viewport.reflectScrolledClipView(clip)
  }

  required init?(coder: NSCoder) { fatalError() }

  override func draw(_ dirtyRect: NSRect) {
    NSColor.windowBackgroundColor.setFill()
    bounds.fill()
  }

  @objc private func adjust(_ sender: NSButton) {
    if sender.tag == 3 { (window as? Panel)?.closeDetail(); return }
    zoom(sender.tag)
  }

  func zoom(_ command: Int) {
    let factor = viewport.magnification * (command == 0 ? 0.75 : 4.0 / 3)
    viewport.magnification = command == 2 ? fit : min(viewport.maxMagnification, max(viewport.minMagnification, factor))
  }
}
