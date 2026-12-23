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
    updateHistoryKey()
    _ = row("暂停采集", "pause.circle", #selector(command(_:)))
    menu.addItem(.separator())
    for (index, key) in [kVK_ANSI_A, kVK_ANSI_X].enumerated() {
      let item = row(
        index == 0 ? "截屏" : "滚动长截图", index == 0 ? "viewfinder" : "arrow.up.and.down.square",
        #selector(capture(_:)), index == 0 ? "a" : "x", [.control, .command])
      item.tag = index
      if !isolated {
        var ref: EventHotKeyRef?
        if RegisterEventHotKey(
          UInt32(key), UInt32(controlKey | cmdKey),
          EventHotKeyID(signature: 0x5348_4F54, id: UInt32(index)), GetApplicationEventTarget(), 0,
          &ref) != noErr
        {
          item.keyEquivalent = ""
          item.toolTip = L("快捷键冲突，请从菜单打开")
        }
      }
    }
    menu.addItem(.separator())
    row("清除未固定项…", "trash", #selector(command(_:))).tag = 1
    row("清除全部…", "trash.slash", #selector(command(_:))).tag = 2
    menu.addItem(.separator())
    _ = row("设置…", "gearshape", #selector(preferences), ",")
    row("退出 ClipLite", "power", #selector(NSApplication.terminate(_:)), "q").target = NSApp
  }

  func updateHistoryKey() {
    historyItem?.keyEquivalent = hot == nil ? "" : letters[keyIndex].lowercased()
    historyItem?.keyEquivalentModifierMask = [.command, .shift]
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
    if key.signature == 0x5348_4F54 {
      beginCapture(long: key.id == 1)
    } else if shot == nil {
      toggle()
    }
  }
}
