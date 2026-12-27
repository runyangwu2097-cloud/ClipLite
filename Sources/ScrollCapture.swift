import AppKit
import Carbon

extension CaptureSession {
  func startScroll() {
    guard !busy, !inFlight, let source, let first = canvas.crop(), !canvas.longEditor,
      canvas.marks.isEmpty
    else { return }
    guard first.height >= 80, first.width >= 48, first.width <= 33_000_000 / first.height else {
      failure(L("选区太小或太大，请重新框选滚动内容"))
      return
    }
    busy = true
    queue.async { [weak self] in
      let builder = try? ScrollImage(first)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.active else { return }
        self.busy = false
        guard let builder else {
          self.failure(L("无法初始化长截图"))
          return
        }
        self.scrolling = builder
        self.window?.orderOut(nil)
        self.canvas.photo = nil
        // The menu may have been opened over a different application.
        let origin = CGDisplayBounds(source.id).origin
        let point = CGPoint(x: origin.x + self.canvas.selection.midX,
                            y: origin.y + source.bounds.height - self.canvas.selection.midY)
        if let owner = Self.owner(at: point) { self.target = owner }
        self.target?.activate(options: [.activateIgnoringOtherApps])
        self.displayControls(source)
      }
    }
  }
  private static func owner(at point: CGPoint) -> NSRunningApplication? {
    let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], 0)
    for window in list as? [[String: Any]] ?? [] {
      guard window[kCGWindowLayer as String] as? Int == 0,
            let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != getpid(),
            let rect = window[kCGWindowBounds as String] as? [String: Any],
            let bounds = CGRect(dictionaryRepresentation: rect as CFDictionary),
            bounds.contains(point) else { continue }
      return NSRunningApplication(processIdentifier: pid)
    }
    return nil
  }

  func scrollToolbar() -> NSStackView {
    let bar = toolStrip()
    state.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    if state.constraints.isEmpty { state.widthAnchor.constraint(equalToConstant: 270).isActive = true }
    state.textColor = .white
    state.stringValue = L("在选区内缓慢上下滚动")
    bar.addArrangedSubview(state)
    bar.addArrangedSubview(toolButton("sidebar.right", L("切换预览位置"), self, #selector(swapSide)))
    bar.addArrangedSubview(toolButton("eye.slash", L("收起预览"), self, #selector(togglePreview(_:))))
    let auto = NSButton(title: L("自动滚动"), target: self, action: #selector(toggleAuto))
    autoButton = auto
    bar.addArrangedSubview(auto)
    bar.addArrangedSubview(NSButton(title: L("取消"), target: self, action: #selector(cancelScroll)))
    bar.addArrangedSubview(NSButton(title: L("完成"), target: self, action: #selector(done)))
    auto.widthAnchor.constraint(equalToConstant: 110).isActive = true
    return bar
  }

  @objc func swapSide() {
    guide?.swapSide()
  }

  private func previewButton(_ button: NSButton) {
    let hidden = guide?.collapsed == true
    let label = hidden ? L("展开预览") : L("收起预览")
    button.image = NSImage(systemSymbolName: hidden ? "eye" : "eye.slash", accessibilityDescription: label)
    button.toolTip = label
    button.setAccessibilityLabel(label)
  }

  @objc func togglePreview(_ sender: NSButton) {
    guide?.collapsed.toggle()
    previewButton(sender)
  }

  func refreshCaptureLanguage() {
    guard let panel = controls, let bar = panel.contentView as? NSStackView else {
      canvas.updateTools()
      return
    }
    state.stringValue = L("在选区内缓慢上下滚动")
    for case let button as NSButton in bar.arrangedSubviews {
      switch button.action {
      case #selector(togglePreview(_:)): previewButton(button)
      case #selector(swapSide):
        button.toolTip = L("切换预览位置")
        button.setAccessibilityLabel(button.toolTip)
      case #selector(toggleAuto): button.title = automatic ? L("暂停滚动") : L("自动滚动")
      case #selector(cancelScroll): button.title = L("取消")
      case #selector(done): button.title = L("完成")
      default: break
      }
    }
    panel.setContentSize(bar.fittingSize)
    guide?.needsDisplay = true
  }

  func displayControls(_ src: ScreenSource) {
    let mask = NSPanel(
      contentRect: src.screen.frame, styleMask: [.borderless, .nonactivatingPanel],
      backing: .buffered, defer: false)
    mask.isReleasedWhenClosed = false
    mask.isOpaque = false
    mask.backgroundColor = .clear
    mask.ignoresMouseEvents = true
    mask.hasShadow = false
    mask.hidesOnDeactivate = false
    mask.level = .screenSaver
    mask.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
    let guide = ScrollGuide(frame: src.bounds)
    guide.area = canvas.selection
    guide.visible = src.screen.visibleFrame.offsetBy(dx: -src.screen.frame.minX, dy: -src.screen.frame.minY)
    guide.pixelHeight = scrolling?.rows ?? 0
    guide.viewport = scrolling?.viewport ?? 0..<0
    guide.rowLimit = scrolling?.rowLimit ?? 32760
    guide.preview = scrolling?.miniature()
    mask.contentView = guide
    mask.orderFrontRegardless()
    border = mask
    self.guide = guide
    let bar = scrollToolbar()
    let s = bar.fittingSize
    let f = src.screen.visibleFrame
    let area = canvas.selection.offsetBy(dx: src.screen.frame.minX, dy: src.screen.frame.minY)
    let x = min(f.maxX - s.width - 6, max(f.minX + 6, area.midX - s.width / 2))
    let y =
      area.minY > f.minY + s.height + 12
      ? area.minY - s.height - 8 : min(f.maxY - s.height - 5, area.maxY + 8)
    let p = NSPanel(
      contentRect: NSMakeRect(x, y, s.width, s.height),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false
    p.level = .screenSaver
    p.hidesOnDeactivate = false
    p.isOpaque = false
    p.backgroundColor = .clear
    p.collectionBehavior = [.fullScreenAuxiliary, .canJoinAllSpaces]
    p.contentView = bar
    p.isMovableByWindowBackground = true
    controls = p
    // On macOS 13 capture below both the guide and the controls.
    src.overlay = CGWindowID(mask.windowNumber)
    guide.toolbar = p.frame.offsetBy(dx: -src.screen.frame.minX, dy: -src.screen.frame.minY)
    guide.screenOrigin = src.screen.frame.origin
    for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
      NotificationCenter.default.addObserver(guide, selector: #selector(ScrollGuide.moved(_:)), name: name, object: p)
    }
    p.orderFrontRegardless()
    _ = RegisterEventHotKey(
      UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x4553_4350, id: 0),
      GetApplicationEventTarget(), 0, &escape)
    // Listen only while the selection is live. A wheel event wakes sampling,
    // never moves the highlight directly: the target may clamp or ignore it.
    scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] _ in
      guard let self, !self.automatic, area.contains(NSEvent.mouseLocation) else { return }
      let now = ProcessInfo.processInfo.systemUptime
      self.fastUntil = now + 0.85
      self.nextSample = min(self.nextSample, now + 0.012)
    }
    timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
      guard let self, !self.inFlight else { return }
      let now = ProcessInfo.processInfo.systemUptime
      guard now >= self.nextSample else { return }
      self.nextSample = now + (self.automatic ? 0.32 : now < self.fastUntil ? 0 : 0.20)
      self.tick()
    }
  }
  @objc func toggleAuto() {
    if !automatic && !AXIsProcessTrusted() {
      state.stringValue = L("自动滚动需辅助功能权限，可手动滚动")
      return
    }
    automatic.toggle()
    misses = 0
    firstMiss = nil
    nextSample = 0
    still = 0
    autoButton?.title = automatic ? L("暂停滚动") : L("自动滚动")
  }
  @objc func cancelScroll() { cancel() }
  func endTracking() {
    if let scrollMonitor {
      NSEvent.removeMonitor(scrollMonitor)
      self.scrollMonitor = nil
    }
    if let escape {
      UnregisterEventHotKey(escape)
      self.escape = nil
    }
    timer?.invalidate()
    timer = nil
    automatic = false
    controls?.orderOut(nil)
    controls?.close()
    controls = nil
    border?.orderOut(nil)
    border?.close()
    border = nil
    guide = nil
    autoButton = nil
  }
  func tick() {
    guard active, !inFlight, !finishing, let source, let scrolling else { return }
    if let target, target != NSRunningApplication.current,
      NSWorkspace.shared.frontmostApplication != target
    {
      automatic = false
      autoButton?.title = L("自动滚动")
      state.stringValue = L("已暂停，请返回原窗口或点完成")
      return
    }
    if automatic && misses == 0 {
      let r = canvas.selection
      if AXIsProcessTrusted(), let target, target != NSRunningApplication.current, target.isActive,
        let event = CGEvent(
          scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
          wheel1: -Int32(max(8, min(120, r.height * 0.18))), wheel2: 0, wheel3: 0)
      {
        let origin = CGDisplayBounds(source.id).origin
        event.location = CGPoint(x: origin.x + r.midX, y: origin.y + source.bounds.height - r.midY)
        guard Self.owner(at: event.location)?.processIdentifier == target.processIdentifier else {
          toggleAuto()
          state.stringValue = L("已暂停，请返回原窗口或点完成")
          return
        }
        event.post(tap: .cghidEventTap)
      } else {
        automatic = false
        autoButton?.title = L("自动滚动")
        state.stringValue = L("无法自动滚动，请手动操作")
      }
    }
    inFlight = true
    let serial = generation
    Task { @MainActor [weak self] in
      guard let self else { return }
      if self.automatic { try? await Task.sleep(nanoseconds: 260_000_000) }
      guard self.active, self.generation == serial else { return }
      do {
        let frame = try await source.read(self.canvas.selection)
        guard self.active, self.generation == serial else { return }
        if let target = self.target, target != NSRunningApplication.current,
          NSWorkspace.shared.frontmostApplication != target
        {
          self.inFlight = false
          if self.finishRequested { self.finish() }
          return
        }
        self.consume(frame, using: scrolling, serial: serial)
      } catch {
        self.inFlight = false
        self.timer?.invalidate()
        self.state.stringValue = L("截屏中断，可保留已拼接部分")
        if self.finishRequested { self.finish() }
      }
    }
  }
  private func showProgress(_ text: String) {
    if state.stringValue != text { state.stringValue = text }
  }

  private func consume(_ frame: CGImage, using scrolling: ScrollImage, serial: Int) {
    queue.async { [weak self] in
      let result = try? scrolling.append(frame)
      let preview: CGImage?
      if case .added = result { preview = scrolling.miniature() } else { preview = nil }
      let height = scrolling.rows
      let viewport = scrolling.viewport
      DispatchQueue.main.async { [weak self] in
        guard let self, self.active, self.generation == serial else { return }
        self.inFlight = false
        if let preview {
          self.guide?.pixelHeight = height
          self.guide?.preview = preview
        }
        let visible = result == .unmatched ? 0..<0 : viewport
        if self.guide?.viewport != visible { self.guide?.viewport = visible }
        let recovering = self.misses > 0
        if result != .unmatched { self.misses = 0; self.firstMiss = nil }
        let now = ProcessInfo.processInfo.systemUptime
        if self.finishRequested {
          self.finish()
          return
        }
        switch result {
        case .added, .revisited:
          self.still = 0
          self.fastUntil = now + 0.85
          if !self.automatic { self.nextSample = 0 }
          self.showProgress(self.guide?.nearLimit == true ? L("即将达到长图上限") : L("在选区内缓慢上下滚动"))
        case .same:
          self.still += 1
          if recovering { self.showProgress(L("在选区内缓慢上下滚动")) }
          if self.automatic && self.still >= 4 {
            self.toggleAuto()
            self.showProgress(L("画面未变化，可点完成"))
          }
        case .unmatched:
          self.misses += 1
          if self.firstMiss == nil { self.firstMiss = now }
          // An increased frame rate must not shorten the recovery grace period.
          guard let since = self.firstMiss, now - since >= 0.7 else { return }
          if self.automatic { self.toggleAuto() }
          self.showProgress(L("请滚回已截取区域再继续"))
        case .limit:
          self.finish()
          app.notice(L("已达到长图上限"))
          return
        case nil:
          self.state.stringValue = L("画面尺寸变化，请完成或取消")
          self.timer?.invalidate()
        }
      }
    }
  }
  @objc func done() {
    guard !finishing, !finishRequested else { return }
    let canRead = timer?.isValid == true
    timer?.invalidate()
    if !inFlight, canRead, NSWorkspace.shared.frontmostApplication == target {
      automatic = false
      tick()
    }
    finishRequested = true
    if !inFlight { finish() }
  }
  private func finish() {
    guard active, !finishing, let scrolling else { return }
    finishing = true
    generation += 1
    endTracking()
    queue.async { [weak self] in
      let result = try? scrolling.render()
      DispatchQueue.main.async { [weak self] in
        guard let self, self.active else { return }
        self.scrolling = nil
        self.inFlight = false
        guard let result else {
          self.cancel()
          app.alert(L("长图生成失败"))
          return
        }
        self.canvas.setPhoto(result, editor: true)
        self.focus()
      }
    }
  }
}

// The guide is not interactive. Only the compact control strip intercepts clicks.
final class ScrollGuide: NSView {
  var area = CGRect.zero
  var visible = CGRect.zero
  var toolbar = CGRect.zero { didSet { needsDisplay = true } }
  var screenOrigin = CGPoint.zero
  var collapsed = false { didSet { needsDisplay = true } }
  private var preferredRight: Bool?
  var viewport = 0..<0 { didSet { needsDisplay = true } }
  var rowLimit = 32760
  var nearLimit: Bool { pixelHeight * 10 >= rowLimit * 9 }

  @objc func moved(_ notification: Notification) {
    guard let panel = notification.object as? NSPanel else { return }
    toolbar = panel.frame.offsetBy(dx: -screenOrigin.x, dy: -screenOrigin.y)
  }

  func swapSide() {
    guard let preview else { return }
    let safe = (visible.isEmpty ? bounds : visible).insetBy(dx: 12, dy: 12)
    let width = previewFrame(for: preview).width
    let right = safe.maxX - area.maxX >= width + 10
    let left = area.minX - safe.minX >= width + 10
    preferredRight = !(preferredRight ?? (right || !left))
    needsDisplay = true
  }

  func band(_ rows: Range<Int>, in rect: CGRect) -> CGRect {
    let scale = rect.height / CGFloat(max(pixelHeight, 1))
    let height = CGFloat(rows.count) * scale
    let y = min(rect.maxY - height, max(rect.minY, rect.maxY - CGFloat(rows.upperBound) * scale))
    return CGRect(x: rect.minX, y: y, width: rect.width, height: height)
  }

  var pixelHeight = 0
  var preview: CGImage? { didSet { needsDisplay = true } }
  override func draw(_ dirtyRect: NSRect) {
    let path = NSBezierPath(rect: bounds)
    path.appendRect(area)
    path.windingRule = .evenOdd
    NSColor.black.withAlphaComponent(0.32).setFill()
    path.fill()
    NSColor.systemCyan.setStroke()
    let edge = NSBezierPath(rect: area.insetBy(dx: -1, dy: -1))
    edge.lineWidth = 1.5
    edge.stroke()
    guard let preview, !collapsed else { return }
    let box = previewFrame(for: preview)
    NSColor(white: 0.09, alpha: 0.95).setFill()
    NSBezierPath(roundedRect: box, xRadius: 9, yRadius: 9).fill()
    let image = box.insetBy(dx: 8, dy: 8)
    let scale = min(image.width / CGFloat(preview.width), (image.height - 24) / CGFloat(preview.height))
    let w = CGFloat(preview.width) * scale
    let rect = NSMakeRect(image.midX - w / 2, image.minY, w, CGFloat(preview.height) * scale)
    NSGraphicsContext.current?.cgContext.draw(preview, in: rect)
    if !viewport.isEmpty {
      let current = band(viewport, in: rect)
      NSColor.black.withAlphaComponent(0.52).setFill()
      NSMakeRect(rect.minX, rect.minY, rect.width, current.minY - rect.minY).fill()
      NSMakeRect(rect.minX, current.maxY, rect.width, rect.maxY - current.maxY).fill()
      NSColor(srgbRed: 0.05, green: 0.87, blue: 0.59, alpha: 1).setStroke()
      let outline = NSBezierPath(rect: current)
      outline.lineWidth = 2
      outline.stroke()
    }
    let caption = L(nearLimit ? "即将达上限 · %d px" : "预览 · %d px", pixelHeight) as NSString
    caption.draw(at: NSPoint(x: image.minX, y: image.maxY - 16), withAttributes: [
      .foregroundColor: nearLimit ? NSColor.systemOrange : NSColor.white, .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
  }

  func previewFrame(for image: CGImage) -> CGRect {
    let safe = (visible.isEmpty ? bounds : visible).insetBy(dx: 12, dy: 12)
    let width = min(safe.width, max(184, CGFloat(image.width) + 16))
    let height = min(safe.height * 0.65, CGFloat(image.height) + 40)
    let right = safe.maxX - area.maxX >= width + 10
    let left = area.minX - safe.minX >= width + 10
    let onRight = preferredRight ?? (right || !left)
    let x = onRight ? (right ? area.maxX + 10 : safe.maxX - width)
                    : (left ? area.minX - width - 10 : safe.minX)
    let y = min(safe.maxY - height, max(safe.minY, area.maxY - height))
    var frame = CGRect(x: x, y: y, width: width, height: height)
    let avoid = toolbar.insetBy(dx: -8, dy: -8)
    if frame.intersects(avoid) {
      let opposite = onRight ? safe.minX : safe.maxX - width
      if max(avoid.minY - safe.minY, safe.maxY - avoid.maxY) < height,
         !CGRect(x: opposite, y: y, width: width, height: height).intersects(avoid) {
        frame.origin.x = opposite
        return frame
      }
      let below = avoid.minY - safe.minY
      let above = safe.maxY - avoid.maxY
      frame.size.height = min(height, max(below, above))
      frame.origin.y = below >= above ? avoid.minY - frame.height : avoid.maxY
    }
    return frame
  }
}
