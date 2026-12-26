import AppKit
import Carbon

if CommandLine.arguments.dropFirst().first == "--decode-stream" {
  decodeStream()
  exit(0)
}

#if TEST
  let isolated = true
#else
  let isolated = false
#endif
if !isolated && CommandLine.arguments.contains("--check-paste-access") {
  print(AXIsProcessTrusted() ? "granted" : "not-granted")
  exit(0)
}
if !isolated && CommandLine.arguments.contains("--check-screen-access") {
  print(CGPreflightScreenCaptureAccess() ? "granted" : "not-confirmed")
  exit(0)
}
let root =
  isolated
  ? URL(
    fileURLWithPath: ProcessInfo.processInfo.environment["CLIP_TEST"] ?? NSTemporaryDirectory()
      + UUID()
      .uuidString)
  : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("ClipLite")
let worker = DispatchQueue(label: "history", autoreleaseFrequency: .workItem)
let store = Store()
final class App: NSObject, NSApplicationDelegate {
  let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
  var panel: Panel?
  var historyItem: NSMenuItem?
  var screenAccess = ScreenAccess()
  var shot: CaptureSession?
  var pins = [NSPanel]()
  lazy var settings = Settings()
  @objc func preferences() { settings.show() }
  @objc func suspend() {
    shot?.cancel()
    clip.sleeping = true
    panel?.dismiss()
  }
  @objc func resume() {
    clip.reset()
    clip.sleeping = false
  }
  @objc func sleepNow() {
    shot?.cancel()
    clip.locked = true
    panel?.dismiss()
  }
  @objc func wakeNow() {
    clip.reset()
    clip.locked = false
  }
  let shortcuts = Shortcuts()
  lazy var guide = Guide()
  var awaitingConsent = false

  func applicationDidFinishLaunching(_: Notification) {
    pressure.setEventHandler { [weak self] in
      previews.pressure = self?.pressure.data.contains(.normal) != true
      if previews.pressure { worker.async { store.releaseMemory() } }
      previews.purge()
    }
    pressure.resume()
    Timer
      .scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in
        worker.async {
          do { try store.clean() } catch { DispatchQueue.main.async { app.notice(L("清理失败")) } }
        }
      }
    NotificationCenter.default.addObserver(self, selector: #selector(localeChanged),
      name: NSLocale.currentLocaleDidChangeNotification, object: nil)
    makeMenu()
    DistributedNotificationCenter.default().addObserver(
      self,
      selector: #selector(sleepNow),
      name: .init("com.apple.screenIsLocked"),
      object: nil
    )
    DistributedNotificationCenter.default().addObserver(
      self,
      selector: #selector(wakeNow),
      name: .init("com.apple.screenIsUnlocked"),
      object: nil
    )
    let center = NSWorkspace.shared.notificationCenter
    center.addObserver(
      self,
      selector: #selector(suspend),
      name: NSWorkspace.willSleepNotification,
      object: nil
    )
    center.addObserver(
      self, selector: #selector(resume), name: NSWorkspace.didWakeNotification, object: nil)
    var spec = EventTypeSpec(
      eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
    InstallEventHandler(
      GetApplicationEventTarget(),
      { _, event, _ in
        app.dispatchKey(event)
        return noErr
      },
      1,
      &spec,
      nil,
      nil
    )
    clip.reset()
    if !isolated {
      let prefs = UserDefaults.standard
      if prefs.object(forKey: "historyConsent") == nil {
        prefs.set(FileManager.default.fileExists(atPath: root.appendingPathComponent("history.sqlite").path),
          forKey: "historyConsent")
      }
      awaitingConsent = !prefs.bool(forKey: "historyConsent")
      shortcuts.start()
      if awaitingConsent { welcome() }
      else if shortcuts.items.contains(where: { $0.toolTip != nil }) {
        alert(L("快捷键冲突，请在菜单栏的设置中改键"))
      }
    }
    worker.async {
      do {
        try store.open()
        DispatchQueue.main.async {
          if store.missing { self.notice(L("部分图片缺失")) }
          Timer
            .scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
              self?.clip.poll()
            }.tolerance = 0.08
          #if TEST
            testInput()
          #else
            if CommandLine.arguments.contains("--request-paste-access") {
              self.preferences()
              self.settings.access()
              print(AXIsProcessTrusted() ? "granted" : "not-granted")
              fflush(stdout)
            }
            if CommandLine.arguments.contains("--show-history") { self.toggle() }
          #endif
        }
      } catch {
        DispatchQueue.main.async {
          self.alert()
          if isolated { exit(1) }
        }
      }
    }
  }

  func alert(_ message: String = L("无法访问历史记录，请检查磁盘与访问权限")) {
    if isolated {
      print("ERROR")
      exit(1)
    }
    let a = NSAlert()
    a.messageText = message
    a.runModal()
  }

  @objc func toggle() {
    if awaitingConsent { welcome(); return }
    guard !clip.locked, !clip.sleeping else { return }
    if let panel {
      panel.dismiss()
      return
    }
    discardShell?.cancel()
    discardShell = nil
    if shell == nil {
      shell = Panel(
        contentRect: NSMakeRect(0, 0, 560, 440), styleMask: [.borderless], backing: .buffered,
        defer: false)
    }
    panel = shell
    panel?.present()
  }

  // Keep one empty AppKit shell. No query, row or preview survives dismissal.
  private var shell: Panel?
  private var discardShell: DispatchWorkItem?

  // AppKit retains dependency contexts for the lifetime of a reused window.
  // Reuse during quick consecutive selections, then return the shell when idle.
  func windowDidHide() {
    panel = nil
    discardShell?.cancel()
    let task = DispatchWorkItem { [weak self] in
      guard let self, self.panel == nil else { return }
      self.dropWindow()
    }
    discardShell = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 10, execute: task)
  }

  func dropWindow() {
    panel?.dismiss()
    discardShell?.cancel()
    discardShell = nil
    shell?.close()
    shell = nil
    previews.purge()
  }

  let pressure = DispatchSource.makeMemoryPressureSource(
    eventMask: [.warning, .critical, .normal], queue: .main)
  let clip = Clipboard()
  func notice(_ s: String) {
    status.length = NSStatusItem.variableLength
    status.button?.title = s
    DispatchQueue.main
      .asyncAfter(deadline: .now() + 4) {
        self.status.button?.title = ""
        self.status.length = NSStatusItem.squareLength
      }
  }

  @objc func command(_ sender: NSMenuItem) {
    if sender.tag == 0 {
      if awaitingConsent { welcome(); return }
      clip.paused.toggle()
      clip.reset()
      sender.image = menuIcon(clip.paused ? "play.circle" : "pause.circle")
      sender.title = clip.paused ? L("恢复采集") : L("暂停采集")
      return
    }
    clip.confirming = true
    let filter = sender.tag == 1 ? " WHERE pin=0" : ""
    worker.async {
      guard let count = try? store.sql("SELECT count(*) FROM items" + filter)
      else {
        DispatchQueue.main.async {
          self.clip.confirming = false
          self.alert()
        }
        return
      }
      DispatchQueue.main.async {
        defer { self.clip.confirming = false }
        let a = NSAlert()
        a.messageText = sender.tag == 1 ? L("清除未固定记录（%@ 条）？", count) : L("清除全部记录（%@ 条）？", count)
        a
          .addButton(withTitle: L("取消"))
        a.addButton(withTitle: L("清除"))
        if a.runModal() == .alertSecondButtonReturn {
          self.dropWindow()
          self.clip.reset()
          worker
            .async {
              do {
                try store.sql("DELETE FROM items" + filter)
                try store.collect()
                store.releaseMemory()
              } catch { DispatchQueue.main.async { self.alert() } }
            }
        }
      }
    }
  }
}

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
let app = App()
application.delegate = app
application.run()
