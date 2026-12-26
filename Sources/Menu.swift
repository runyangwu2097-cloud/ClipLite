import AppKit
import Carbon

extension App {
  func makeMenu() {
    status.button?.image = NSImage(
      systemSymbolName: "clipboard", accessibilityDescription: "ClipLite")
    status.button?.toolTip = "ClipLite"
    let menu = NSMenu()
    menu.showsStateColumn = false
    status.menu = menu
    func row(
      _ name: String, _ symbol: String, _ action: Selector, _ key: String = "",
      _ mods: NSEvent.ModifierFlags = .command
    ) -> NSMenuItem {
      let item = menu.addItem(withTitle: L(name), action: action, keyEquivalent: key)
      item.keyEquivalentModifierMask = mods
      item.representedObject = name
      item.target = self
      item.image = menuIcon(symbol)
      return item
    }
    historyItem = row("剪贴板历史", "clock.arrow.circlepath", #selector(toggle))
    shortcuts.items = [historyItem!]
    _ = row("暂停采集", "pause.circle", #selector(command(_:)))
    menu.addItem(.separator())
    for (index, title) in ["截屏", "滚动长截图"].enumerated() {
      let item = row(title, index == 0 ? "viewfinder" : "arrow.up.and.down.square", #selector(capture(_:)))
      item.tag = index
      shortcuts.items.append(item)
    }
    menu.addItem(.separator())
    row("清除未固定项…", "trash", #selector(command(_:))).tag = 1
    row("清除全部…", "trash.slash", #selector(command(_:))).tag = 2
    menu.addItem(.separator())
    _ = row("设置…", "gearshape", #selector(preferences), ",")
    _ = row("关于与使用指南", "info.circle", #selector(welcome))
    row("退出 ClipLite", "power", #selector(NSApplication.terminate(_:)), "q").target = NSApp
  }

  func menuIcon(_ name: String) -> NSImage? {
    let image =
      NSImage(systemSymbolName: name, accessibilityDescription: nil)
      ?? NSImage(systemSymbolName: "rectangle.portrait", accessibilityDescription: nil)
    return image?.withSymbolConfiguration(.init(pointSize: 14, weight: .medium))
  }

  @objc func capture(_ sender: NSMenuItem) { beginCapture(long: sender.tag == 1) }
  func beginCapture(long: Bool) {
    guard !clip.sleeping, !clip.locked, !isolated else { return }
    if let shot {
      shot.cancel()
      return
    }
    panel?.dismiss()
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
      guard let self, self.shot == nil, !self.clip.sleeping, !self.clip.locked else { return }
      let session = CaptureSession()
      self.shot = session
      session.start(long: long)
    }
  }

  func dispatchKey(_ event: EventRef?) {
    var key = EventHotKeyID()
    guard
      GetEventParameter(
        event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &key) == noErr
    else { return }
    if key.signature == 0x4553_4350 {
      shot?.cancel()
      return
    }
    guard key.signature == 0x434C_4950, let action = shortcuts.action(key.id) else { return }
    if action == 0 {
      if shot == nil { toggle() }
    } else { beginCapture(long: action == 2) }
  }
}
