import AppKit

func toolStrip() -> NSStackView {
  let stack = NSStackView()
  stack.orientation = .horizontal
  stack.spacing = 3
  stack.edgeInsets = NSEdgeInsets(top: 6, left: 8, bottom: 6, right: 8)
  stack.wantsLayer = true
  stack.layer?.backgroundColor = NSColor(white: 0.115, alpha: 0.97).cgColor
  stack.layer?.cornerRadius = 12
  stack.appearance = NSAppearance(named: .darkAqua)
  return stack
}
func toolButton(
  _ symbol: String, _ title: String, _ target: AnyObject, _ action: Selector, active: Bool = false
) -> NSButton {
  let image =
    NSImage(systemSymbolName: symbol, accessibilityDescription: title) ?? NSImage(
      systemSymbolName: "circle", accessibilityDescription: title)!
  let b = NSButton(image: image, target: target, action: action)
  b.isBordered = false
  b.toolTip = title
  b.setAccessibilityLabel(title)
  b.contentTintColor = active ? .cyan : .white
  b.widthAnchor.constraint(equalToConstant: 30).isActive = true
  b.heightAnchor.constraint(equalToConstant: 31).isActive = true
  if active {
    b.wantsLayer = true
    b.layer?.cornerRadius = 6
    b.layer?.backgroundColor = NSColor.systemTeal.withAlphaComponent(0.25).cgColor
  }
  return b
}
// Let a drag start anywhere on the canvas, including over the hint.
final class CaptureHint: NSStackView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  func configure(long: Bool, width: CGFloat) {
    orientation = .horizontal
    alignment = .centerY
    spacing = 8
    edgeInsets = NSEdgeInsets(top: 10, left: 16, bottom: 10, right: 16)
    appearance = NSAppearance(named: .darkAqua)
    wantsLayer = true
    layer?.backgroundColor = NSColor(white: 0.11, alpha: 0.94).cgColor
    layer?.cornerRadius = 13

    func label(_ text: String, primary: Bool = false) -> NSTextField {
      let field = NSTextField(labelWithString: text)
      field.font = .systemFont(ofSize: 13, weight: primary ? .medium : .regular)
      field.textColor = primary ? .white : NSColor(white: 0.87, alpha: 1)
      return field
    }
    func divider() {
      let line = NSBox.separator()
      line.heightAnchor.constraint(equalToConstant: 16).isActive = true
      line.widthAnchor.constraint(equalToConstant: 1).isActive = true
      addArrangedSubview(line)
    }
    func shortcut(_ key: String, _ action: String) {
      let cap = NSStackView(views: [label(key, primary: true)])
      cap.edgeInsets = NSEdgeInsets(top: 3, left: 5, bottom: 3, right: 5)
      cap.wantsLayer = true
      cap.layer?.cornerRadius = 5
      cap.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.14).cgColor
      addArrangedSubview(cap)
      addArrangedSubview(label(action))
    }
    let icon = NSImageView()
    icon.image = NSImage(systemSymbolName: long ? "arrow.up.and.down.square" : "viewfinder",
                         accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 16, weight: .medium))
    icon.contentTintColor = .systemTeal
    addArrangedSubview(icon)
    addArrangedSubview(label(long ? L("框选滚动区域") : L("拖动截屏"), primary: true))
    if width >= 520 {
      if long {
        divider()
        addArrangedSubview(label(L("避开固定栏和滚动条")))
      } else {
        if #available(macOS 14, *) {
          divider()
          addArrangedSubview(label(L("单击截取窗口")))
        }
        divider()
        shortcut("⌘A", L("全屏"))
      }
    }
    divider()
    shortcut("Esc", L("取消"))
  }
}

extension Canvas {
  func updateTools() {
    bar.removeFromSuperview()
    prompt.removeFromSuperview()
    if selection.isEmpty {
      prompt = CaptureHint()
      prompt.configure(long: longMode, width: bounds.width)
      addSubview(prompt)
      let size = prompt.fittingSize
      prompt.frame = NSMakeRect(round(bounds.midX - size.width / 2),
                                bounds.maxY - size.height - 56, size.width, size.height)
      return
    }
    bar = toolStrip()
    func divider() {
      let d = NSBox.separator()
      d.heightAnchor.constraint(equalToConstant: 20).isActive = true
      d.widthAnchor.constraint(equalToConstant: 1).isActive = true
      bar.addArrangedSubview(d)
    }
    for kind in Ink.allCases where kind != .move || !longEditor {
      let b = toolButton(kind.symbol, kind.name, self, #selector(pick(_:)), active: kind == tool)
      b.tag = kind.rawValue
      if kind == .move {
        b.isEnabled = marks.isEmpty
        b.toolTip = marks.isEmpty ? L("移动或缩放选区") : L("撤销标注后可调整选区")
      }
      bar.addArrangedSubview(b)
    }
    let color = toolButton("circle.fill", L("切换标注颜色"), self, #selector(changeColor))
    color.contentTintColor = ink
    bar.addArrangedSubview(color)
    let line = toolButton("lineweight", L("切换粗细"), self, #selector(changeWidth))
    line.toolTip = L("线宽 %d · 点击切换", Int(weight))
    bar.addArrangedSubview(line)
    divider()
    func add(_ name: String, _ title: String, _ command: Int, _ enabled: Bool = true) {
      let button = toolButton(name, title, self, #selector(performAction(_:)), active: command == 7)
      button.tag = command
      button.isEnabled = enabled
      bar.addArrangedSubview(button)
    }
    if longEditor {
      add("minus.magnifyingglass", L("缩小") + " ⌘−", 8)
      zoomLabel.removeFromSuperview()
      zoomLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
      zoomLabel.textColor = .white
      zoomLabel.alignment = .center
      if zoomLabel.constraints.isEmpty { zoomLabel.widthAnchor.constraint(equalToConstant: 52).isActive = true }
      bar.addArrangedSubview(zoomLabel)
      redrawEditor()
      add("plus.magnifyingglass", L("放大") + " ⌘+", 9)
      add("arrow.up.left.and.arrow.down.right", L("适应窗口") + " ⌘0", 10)
      add("arrow.left.and.right", L("适应宽度"), 11)
      divider()
    }
    add("arrow.uturn.backward", L("撤销 ⌘Z"), 0, !marks.isEmpty)
    add("arrow.uturn.forward", L("重做 ⇧⌘Z"), 1, !redo.isEmpty)
    if !longEditor { add("arrow.up.and.down.square", L("滚动长截图（先完成滚动再标注）"), 2, marks.isEmpty) }
    add("text.viewfinder", L("提取文字"), 3)
    add("pin", L("贴到桌面"), 4)
    add("square.and.arrow.down", L("存储 PNG ⌘S"), 5)
    divider()
    add("xmark", L("取消 Esc"), 6)
    add("checkmark", L("复制并完成 ↩"), 7)
    addSubview(bar)
    let size = bar.fittingSize
    let x = longEditor ? (bounds.width - size.width) / 2 : min(bounds.width - size.width - 10, max(10, selection.maxX - size.width))
    let y: CGFloat = longEditor ? 12 :
      selection.minY > size.height + 16
      ? selection.minY - size.height - 10
      : (selection.maxY + size.height + 35 < bounds.height ? selection.maxY + 30 : 12)
    bar.frame = CGRect(origin: CGPoint(x: x, y: y), size: size)
    if size.width + 20 > bounds.width {
      let scale = (bounds.width - 20) / size.width
      bar.frame = NSMakeRect(10, y, size.width * scale, size.height * scale)
      bar.bounds = CGRect(origin: .zero, size: size)
    }
    window?.invalidateCursorRects(for: self)
  }
  @objc func pick(_ sender: NSButton) {
    tool = Ink(rawValue: sender.tag) ?? .move
    if tool == .highlight { ink = .systemYellow }
    needsDisplay = true
    updateTools()
  }
  @objc func changeColor() {
    let options: [NSColor] = [
      .systemRed, .systemOrange, .systemYellow, .systemGreen, .systemBlue, .white, .black,
    ]
    ink = options[((options.firstIndex(of: ink) ?? 0) + 1) % options.count]
    updateTools()
  }
  @objc func changeWidth() {
    weight = weight == 3 ? 6 : weight == 6 ? 1 : 3
    updateTools()
  }
  @objc func performAction(_ sender: NSButton) {
    switch sender.tag {
    case 0: undoMark(false)
    case 1: undoMark(true)
    case 2: session?.startScroll()
    case 3: session?.recognize()
    case 4: session?.pin()
    case 5: session?.save()
    case 6: session?.cancel()
    case 7: session?.copy()
    case 8...11: zoomEditor(sender.tag - 8)
    default: break
    }
  }
}
