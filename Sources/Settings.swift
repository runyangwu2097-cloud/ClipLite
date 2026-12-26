import AppKit
import Carbon
import ServiceManagement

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
  let stats = NSTextField(labelWithString: L("正在统计…"))
  let pasteStatus = NSTextField(labelWithString: "")
  let shortcuts = (0..<3).map { _ in NSPopUpButton() }
  let language = NSPopUpButton()
  private var captions = [(NSControl, String)]()
  var refreshTimer: Timer?
  init() {
    super.init(
      contentRect: NSMakeRect(0, 0, 484, 568),
      styleMask: [.titled, .closable],
      backing: .buffered,
      defer: false
    )
    isReleasedWhenClosed = false
    center()
    func add(_ v: NSControl, _ x: Int, _ y: Int, _ width: Int, _ key: String? = nil) {
      v.frame = NSMakeRect(CGFloat(x), CGFloat(y), CGFloat(width), 28)
      contentView?.addSubview(v)
      if let key { captions.append((v, key)) }
    }
    func label(_ key: String, _ y: Int) {
      add(NSTextField(labelWithString: ""), 26, y, 162, key)
    }
    func button(_ key: String, _ action: Selector, _ x: Int, _ y: Int, _ width: Int) {
      add(NSButton(title: "", target: self, action: action), x, y, width, key)
    }
    label("界面语言", 512)
    language.addItems(withTitles: [L("跟随系统"), "简体中文", "English"])
    language.target = self
    language.action = #selector(changeLanguage)
    add(language, 188, 516, 162)
    for (i, title) in ["唤起历史", "截屏", "滚动长截图"].enumerated() {
      label(title, 473 - i * 39)
      let popup = shortcuts[i]
      popup.addItems(withTitles: [L("关闭快捷键")] + Shortcut.options.map(\.title))
      if let key = app.shortcuts.choices[i] { popup.selectItem(withTitle: key.title) }
      add(popup, 188, 477 - i * 39, 122)
    }
    let login = NSButton(checkboxWithTitle: "", target: self, action: #selector(start(_:)))
    login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    add(login, 322, 477, 144, "登录时启动")
    let limits = UserDefaults.standard.array(forKey: "limits") as? [Int] ?? defaults
    let keys = ["文本上限（条）", "图片上限（条）", "文本保留（天）", "图片保留（天）", "总预算（MiB）"]
    for (i, key) in keys.enumerated() {
      label(key, 347 - i * 39)
      fields[i].integerValue = limits[i]
      add(fields[i], 190, 352 - i * 39, 112)
    }
    button("应用更改", #selector(save), 320, 194, 140)
    let separator = NSBox.separator()
    separator.frame = NSMakeRect(24, 161, 436, 1)
    contentView?.addSubview(separator)
    add(stats, 26, 118, 436)
    button("释放缓存", #selector(purge), 22, 80, 125)
    button("辅助功能设置", #selector(access), 153, 80, 136)
    button("截屏权限设置", #selector(screenSettings), 295, 80, 167)
    add(pasteStatus, 26, 31, 436)
    updateLabels()
  }

  @objc func changeLanguage() {
    Language.select(Language.allCases[language.indexOfSelectedItem])
  }

  func updateLabels() {
    for popup in shortcuts { popup.item(at: 0)?.title = L("关闭快捷键") }
    title = L("ClipLite 设置")
    language.item(at: 0)?.title = L("跟随系统")
    language.selectItem(at: Language.allCases.firstIndex(of: Language.choice) ?? 0)
    for (control, key) in captions {
      if let button = control as? NSButton { button.title = L(key) }
      else { control.stringValue = L(key) }
    }
    stats.stringValue = L("正在统计…")
    refresh()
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
      ? L("自动粘贴已授权，单击或按回车粘贴。")
      : L("自动粘贴未授权，请在辅助功能设置中开启 ClipLite。")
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
      let disk = Double(bytes) / 1_048_576
      let memory = footprint()
      DispatchQueue.main.async {
        let format = FloatingPointFormatStyle<Double>.number.locale(Language.locale)
        self.stats.stringValue = L("记录 %@    文件 %@ MiB    内存 %@ MiB", count,
          disk.formatted(format.precision(.fractionLength(2))),
          memory.formatted(format.precision(.fractionLength(1))))
      }
    }
  }

  @objc func save() {
    let limits = fields.map(\.integerValue)
    guard limits.allSatisfy({ (1...1_000_000).contains($0) })
    else {
      app.alert(L("请输入 1 至 1000000 的整数"))
      return
    }
    let old = UserDefaults.standard.array(forKey: "limits") as? [Int] ?? defaults
    if zip(limits, old).contains(where: { $0.0 < $0.1 }) {
      let alert = NSAlert()
      alert.messageText = L("降低限制可能永久删除未固定记录。继续吗？")
      alert.addButton(withTitle: L("取消"))
      alert.addButton(withTitle: L("继续"))
      if alert.runModal() != .alertSecondButtonReturn { return }
    }
    let next: [Shortcut?] = shortcuts.map {
      let i = $0.indexOfSelectedItem
      return i > 0 ? Shortcut.options[i-1] : nil
    }
    guard app.shortcuts.apply(next) else {
      app.alert(L("快捷键已被占用，请选择其他组合"))
      return
    }
    UserDefaults.standard.set(next.map { $0?.title ?? "" }, forKey: "shortcuts")
    if app.guide.isVisible { app.guide.render() }
    UserDefaults.standard.set(limits, forKey: "limits")
    worker
      .async {
        store
          .limits = limits
        do { try store.clean() } catch {
          DispatchQueue.main.async { app.alert(L("清理失败，请检查磁盘")) }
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
        .alert(L("请将应用移入「应用程序」，并检查系统登录项设置"))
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
