import AppKit

extension App {
  @objc func welcome() { guide.show() }
}

final class Guide: NSWindow {
  private var permissionButtons = [NSButton]()
  #if TEST
    var testPermissions = [false, false]
  #endif
  private let accent = NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      ? NSColor(srgbRed: 0.42, green: 0.92, blue: 0.81, alpha: 1)
      : NSColor(srgbRed: 0, green: 0.37, blue: 0.43, alpha: 1)
  }

  init() {
    super.init(contentRect: NSMakeRect(0, 0, 540, 436), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    isReleasedWhenClosed = false
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    center()
  }

  func show() {
    render()
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
  }

  func render() {
    title = L("关于与使用指南")
    let body = NSView(frame: NSMakeRect(0, 0, 540, 436))
    contentView = body
    func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ width: CGFloat,
              _ size: CGFloat = 13, _ weight: NSFont.Weight = .regular,
              _ color: NSColor = .labelColor) {
      let field = NSTextField(wrappingLabelWithString: value)
      field.font = .systemFont(ofSize: size, weight: weight)
      field.textColor = color
      field.frame = NSMakeRect(x, 0, width, 1)
      let height = ceil(field.cell!.cellSize(forBounds: NSMakeRect(0, 0, width, 500)).height)
      field.frame = NSMakeRect(x, y - height, width, height)
      body.addSubview(field)
    }
    func button(_ name: String, _ action: Selector, _ x: CGFloat, _ y: CGFloat,
                _ width: CGFloat, primary: Bool = false) {
      let b = NSButton(title: L(name), target: self, action: action)
      b.frame = NSMakeRect(x, y, width, 32)
      if primary {
        b.keyEquivalent = "\r"
        b.bezelColor = NSColor(srgbRed: 0, green: 0.39, blue: 0.45, alpha: 1)
      }
      body.addSubview(b)
    }
    #if TEST
      let icon = NSImageView(image: NSImage(contentsOfFile: "marketing/ClipLite.iconset/icon_128x128.png")!)
    #else
      let icon = NSImageView(image: NSApp.applicationIconImage)
    #endif
    icon.imageScaling = .scaleProportionallyUpOrDown
    icon.frame = NSMakeRect(22, 346, 80, 80)
    body.addSubview(icon)
    text("LiteKit", 112, 414, 180, 14, .semibold, accent)
    text(app.awaitingConsent ? L("欢迎使用 ClipLite") : "ClipLite", 112, 391, 396, 26, .bold)
    let line = NSBox.separator()
    line.frame = NSMakeRect(32, 334, 476, 1)
    body.addSubview(line)
    let info = Bundle.main.infoDictionary
    let version = info?["CFBundleShortVersionString"] as? String ?? "Dev"
    let build = info?["CFBundleVersion"] as? String ?? "Test"
    text("\(version) (\(build))", 408, 412, 100, 13, .medium, .secondaryLabelColor)
    let labels = [L("剪贴板历史"), L("截屏"), L("滚动长截图")]
    for (i, label) in labels.enumerated() {
      let y = CGFloat(322 - 26 * i)
      text(label, 32, y, 270, 14, .medium)
      let key = app.shortcuts.choices[i]
      let conflict = app.shortcuts.items[i].toolTip != nil
      text(conflict ? L("快捷键冲突") : key?.title ?? L("关闭快捷键"),
           396, y, 112, 14, .semibold, conflict ? .systemOrange : accent)
    }
    let divider = NSBox.separator()
    divider.frame = NSMakeRect(32, 242, 476, 1)
    body.addSubview(divider)
    permissionButtons.removeAll()
    let permissions = [(L("辅助功能"), L("自动粘贴、自动滚动")),
                       (L("屏幕录制"), L("截屏、滚动长截图"))]
    for (i, permission) in permissions.enumerated() {
      let y = CGFloat(227 - 32 * i)
      text(permission.0, 32, y, 148, 13, .medium)
      text(permission.1, 185, y, 207, 13, .regular, .secondaryLabelColor)
      let control = NSButton(title: "", target: self, action: #selector(authorize(_:)))
      control.tag = i
      control.frame = NSMakeRect(396, y - 25, 118, 32)
      body.addSubview(control)
      permissionButtons.append(control)
    }
    refreshPermissions()
    text(L("历史仅存本机，未单独加密。未固定文字默认保留 30 天，图片 3 天。复制密码前请暂停采集。"), 32, 163, 476, 13, .regular, .secondaryLabelColor)
    let links = [("产品官网", #selector(site)), ("更新日志", #selector(releases)),
                 ("意见反馈", #selector(feedback)), ("查看更新", #selector(updates))]
    var x: CGFloat = 32
    for (name, action) in links {
      let link = NSButton(title: L(name), target: self, action: action)
      link.isBordered = false
      link.font = .systemFont(ofSize: 13, weight: .medium)
      link.contentTintColor = accent
      link.sizeToFit()
      link.setFrameOrigin(NSPoint(x: x, y: 81))
      body.addSubview(link)
      x = link.frame.maxX + 24
    }
    let footer = NSBox.separator()
    footer.frame = NSMakeRect(32, 66, 476, 1)
    body.addSubview(footer)
    button("设置…", #selector(settings), 26, 18, 110)
    button(app.awaitingConsent ? "启用历史记录" : "完成", #selector(finish),
           514 - (app.awaitingConsent ? 180 : 110), 18, app.awaitingConsent ? 180 : 110, primary: true)
  }

  override func becomeKey() {
    super.becomeKey()
    refreshPermissions()
  }

  func refreshPermissions() {
    #if TEST
      let access = testPermissions
    #else
      let access = [AXIsProcessTrusted(), CGPreflightScreenCaptureAccess()]
    #endif
    for (button, granted) in zip(permissionButtons, access) {
      button.title = granted ? L("已授权") : L("去授权")
      button.isBordered = !granted
      button.contentTintColor = granted ? .systemGreen : nil
      button.image = granted ? NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: nil) : nil
      button.imagePosition = granted ? .imageLeading : .noImage
      button.setAccessibilityLabel((button.tag == 0 ? L("辅助功能") : L("屏幕录制")) + " " + button.title)
    }
  }

  @objc private func authorize(_ sender: NSButton) {
    guard !isolated else { return }
    if sender.tag == 0 {
      app.settings.access()
    } else {
      if !CGPreflightScreenCaptureAccess() && CGRequestScreenCaptureAccess() {
        refreshPermissions()
        return
      }
      ScreenAccess.openSettings()
    }
  }

  @objc func finish() {
    if app.awaitingConsent {
      app.clip.reset()
      if !isolated { UserDefaults.standard.set(true, forKey: "historyConsent") }
      app.awaitingConsent = false
    }
    close()
  }

  @objc private func settings() { app.preferences() }
  private func open(_ path: String) {
    if !isolated, let url = URL(string: path) { NSWorkspace.shared.open(url) }
  }
  private var home: String {
    "https://litekit.tjqkas.top/" + (Language.current == .english ? "en/" : "")
  }
  @objc private func site() { open(home + "cliplite/") }
  @objc private func updates() { open(home + "downloads/") }
  @objc private func releases() { open("https://github.com/runyangwu2097-cloud/ClipLite/releases") }
  @objc private func feedback() { open("https://github.com/runyangwu2097-cloud/ClipLite/issues") }
}
