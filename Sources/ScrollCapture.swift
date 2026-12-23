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
        self.target?.activate(options: [])
        self.displayControls(source)
      }
    }
  }
  func scrollToolbar() -> NSStackView {
    let bar = toolStrip()
    state.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
    if state.constraints.isEmpty { state.widthAnchor.constraint(equalToConstant: 270).isActive = true }
    state.textColor = .white
    state.stringValue = L("在选区内缓慢向下滚动")
    bar.addArrangedSubview(state)
    let auto = NSButton(title: L("自动滚动"), target: self, action: #selector(toggleAuto))
    autoButton = auto
    bar.addArrangedSubview(auto)
    bar.addArrangedSubview(NSButton(title: L("取消"), target: self, action: #selector(cancelScroll)))
    bar.addArrangedSubview(NSButton(title: L("完成"), target: self, action: #selector(done)))
    auto.widthAnchor.constraint(equalToConstant: 110).isActive = true
    return bar
  }

  func refreshCaptureLanguage() {
    guard let panel = controls, let bar = panel.contentView as? NSStackView else {
      canvas.updateTools()
      return
    }
    state.stringValue = L("在选区内缓慢向下滚动")
    for case let button as NSButton in bar.arrangedSubviews {
      switch button.action {
      case #selector(toggleAuto): button.title = automatic ? L("暂停滚动") : L("自动滚动")
      case #selector(cancelScroll): button.title = L("取消")
      case #selector(done): button.title = L("完成")
      default: break
      }
    }
    panel.setContentSize(bar.fittingSize)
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
    src.overlay = CGWindowID(p.windowNumber)
    p.orderFrontRegardless()
    _ = RegisterEventHotKey(
      UInt32(kVK_Escape), 0, EventHotKeyID(signature: 0x4553_4350, id: 0),
      GetApplicationEventTarget(), 0, &escape)
    timer = Timer.scheduledTimer(withTimeInterval: 0.38, repeats: true) { [weak self] _ in
      self?.tick()
    }
  }
  @objc func toggleAuto() {
    if !automatic && !AXIsProcessTrusted() {
      state.stringValue = L("自动滚动需辅助功能权限，可手动滚动")
      return
    }
    automatic.toggle()
    still = 0
    autoButton?.title = automatic ? L("暂停滚动") : L("自动滚动")
  }
  @objc func cancelScroll() { cancel() }
  func endTracking() {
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
    if automatic {
      let r = canvas.selection
      if AXIsProcessTrusted(), let target, target != NSRunningApplication.current, target.isActive,
        let event = CGEvent(
          scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
          wheel1: -Int32(max(16, min(240, r.height * 0.32))), wheel2: 0, wheel3: 0)
      {
        let origin = CGDisplayBounds(source.id).origin
        event.location = CGPoint(x: origin.x + r.midX, y: origin.y + source.bounds.height - r.midY)
        event.postToPid(target.processIdentifier)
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
      if self.automatic { try? await Task.sleep(nanoseconds: 200_000_000) }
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
  private func consume(_ frame: CGImage, using scrolling: ScrollImage, serial: Int) {
    queue.async { [weak self] in
      let result = try? scrolling.append(frame)
      let preview: CGImage?
      if case .added = result { preview = scrolling.miniature() } else { preview = nil }
      let height = scrolling.rows
      DispatchQueue.main.async { [weak self] in
        guard let self, self.active, self.generation == serial else { return }
        self.inFlight = false
        if let preview { self.guide?.preview = preview }
        if self.finishRequested {
          self.finish()
          return
        }
        switch result {
        case .added:
          self.still = 0
          self.state.stringValue = L("已拼接  %d × %d px", frame.width, height)
        case .same:
          self.still += 1
          if self.automatic && self.still >= 4 {
            self.toggleAuto()
            self.state.stringValue = L("画面未变化，可点完成")
          }
          if self.still > 240 {
            self.done()
            return
          }
        case .unmatched:
          if self.automatic { self.toggleAuto() }
          self.state.stringValue = L("未匹配，请向上回滚一小段")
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
    guard let preview else { return }
    let toRight = bounds.maxX - area.maxX > 146
    guard toRight || area.minX > 146 else { return }
    let width = CGFloat(preview.width)
    let height = CGFloat(preview.height)
    let x = toRight ? area.maxX + 16 : area.minX - 16 - width
    let frame = NSMakeRect(x, max(24, area.maxY - height), width, height)
    NSColor(white: 0.12, alpha: 0.94).setFill()
    NSBezierPath(roundedRect: frame.insetBy(dx: -6, dy: -6), xRadius: 8, yRadius: 8).fill()
    NSGraphicsContext.current?.cgContext.draw(preview, in: frame)
  }
}
