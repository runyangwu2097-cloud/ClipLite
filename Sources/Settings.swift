import AppKit
import Carbon
import ServiceManagement

let keys = [
  kVK_ANSI_C,
  kVK_ANSI_V,
  kVK_ANSI_B,
  kVK_ANSI_H,
  kVK_ANSI_J,
  kVK_ANSI_K,
  kVK_ANSI_L,
  kVK_ANSI_M,
  kVK_ANSI_Y,
]
let letters = ["C", "V", "B", "H", "J", "K", "L", "M", "Y"]
var keyIndex: Int { min(max(UserDefaults.standard.integer(forKey: "shortcut"), 0), keys.count - 1) }
func footprint() -> Double {
  var info = task_vm_info_data_t()
  var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / 4)
  let r = withUnsafeMutablePointer(to: &info) { ptr in
    ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
      task_info(
        mach_task_self_,
        task_flavor_t(TASK_VM_INFO),
        $0,
        &count
      )
    }
  }
  return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
}

final class Settings: NSWindow {
  let fields = (0..<5).map { _ in NSTextField() }
  let stats = NSTextField(labelWithString: "正在统计…")
  let pasteStatus = NSTextField(labelWithString: "")
  let shortcut = NSPopUpButton()
  var refreshTimer: Timer?
  init() {
    super.init(
      contentRect: NSMakeRect(0, 0, 434, 454),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    isReleasedWhenClosed = false
    title = "ClipLite 设置"
    center()
    func add(_ v: NSView, _ x: Int, _ y: Int, _ width: Int) {
      v.frame = NSMakeRect(CGFloat(x), CGFloat(y), CGFloat(width), 28)
      contentView?.addSubview(v)
    }
    add(NSTextField(labelWithString: "唤起历史"), 26, 396, 110)
    shortcut.addItems(withTitles: letters.map { "⌘ ⇧ " + $0 })
    shortcut.selectItem(at: keyIndex)
    add(shortcut, 152, 400, 100)
    let login = NSButton(checkboxWithTitle: "登录时启动", target: self, action: #selector(start(_:)))
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    add(login, 282, 400, 130)
    let limits = UserDefaults.standard.array(forKey: "limits") as? [Int] ?? defaults
    for (i, label) in ["文本上限（条）", "图片上限（条）", "文本保留（天）", "图片保留（天）", "总预算（MiB）"].enumerated() {
      add(NSTextField(labelWithString: label), 26, 347 - i * 39, 145)
      fields[i].integerValue = limits[i]
      add(fields[i], 180, 352 - i * 39, 105)
    }
    add(NSButton(title: "应用更改", target: self, action: #selector(save)), 304, 194, 106)
    add(NSBox.separator(), 24, 150, 386)
    add(stats, 26, 118, 390)
    add(NSButton(title: "释放缓存", target: self, action: #selector(purge)), 24, 80, 115)
    add(NSButton(title: "辅助功能设置", target: self, action: #selector(access)), 148, 80, 125)
    add(NSButton(title: "截屏权限设置", target: self, action: #selector(screenSettings)), 282, 80, 128)
    add(pasteStatus, 26, 31, 390)
  }

  @objc private func screenSettings() { ScreenAccess.openSettings() }

  func show() {
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
    refresh()
    refreshTimer?.invalidate()
    refreshTimer =
      Timer
      .scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
  }

  override func close() {
    refreshTimer?.invalidate()
    super.close()
  }
  func refresh() {
    guard isVisible else { return }
    pasteStatus.stringValue = AXIsProcessTrusted()
      ? "自动粘贴已授权，单击或按回车粘贴。"
      : "自动粘贴未授权，请在辅助功能设置中开启 ClipLite。"
    worker.async {
      let count = (try? store.sql("SELECT count(*) FROM items")) ?? "—"
      var bytes = 0
      if let files = FileManager.default.enumerator(
        at: root, includingPropertiesForKeys: [.fileSizeKey])
      {
        for case let url as URL in files {
          bytes += (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
      }
      let label =
        count
        + String(
          format: " 条    文件 %.2f MiB    内存 %.1f MiB",
          Double(bytes) / 1_048_576,
          footprint()
        )
      DispatchQueue.main.async { self.stats.stringValue = label }
    }
  }

  @objc func save() {
    let limits = fields.map(\.integerValue)
    let i = shortcut.indexOfSelectedItem
    guard limits.allSatisfy({ (1...1_000_000).contains($0) })
    else {
      app.alert("请输入 1 至 1000000 的整数")
      return
    }
    let old = UserDefaults.standard.array(forKey: "limits") as? [Int] ?? defaults
    if zip(limits, old).contains(where: { $0.0 < $0.1 }) {
      let alert = NSAlert()
      alert.messageText = "降低限制可能永久删除未固定记录。继续吗？"
      alert.addButton(withTitle: "取消")
      alert.addButton(withTitle: "继续")
      if alert.runModal() != .alertSecondButtonReturn { return }
    }
    if i != keyIndex || app.hot == nil {
      guard app.register(keys[i])
      else {
        shortcut.selectItem(at: keyIndex)
        app.alert("快捷键已被占用，请选择其他组合")
        return
      }
      UserDefaults.standard.set(i, forKey: "shortcut")
      app.updateHistoryKey()
    }
    UserDefaults.standard.set(limits, forKey: "limits")
    worker
      .async {
        store
          .limits = limits
        do { try store.clean() } catch {
          DispatchQueue.main.async { app.alert("清理失败，请检查磁盘") }
        }
      }
    refresh()
  }

  @objc func purge() {
    previews.purge()
    refresh()
  }
  @objc func access() {
    guard !isolated else { return }
    if !AXIsProcessTrusted() {
      // Ask macOS to identify the live application instead of making users pick a copy.
      let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true]
      _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }
    NSWorkspace.shared
      .open(
        URL(
          string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
  }

  @objc func start(_ sender: NSButton) {
    do {
      if sender.state == .on {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch {
      sender.state = SMAppService.mainApp.status == .enabled ? .on : .off
      app
        .alert("请将应用移入「应用程序」，并检查系统登录项设置")
    }
  }
}

extension NSBox {
  static func separator() -> NSBox {
    let box = NSBox()
    box.boxType = .separator
    return box
  }
}
