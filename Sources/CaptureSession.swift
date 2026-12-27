import AppKit
import Carbon
import UniformTypeIdentifiers
import Vision
import ScreenCaptureKit

struct ScreenAccess {
  private(set) var denied = false

  enum Response { case explain, reminder, failed }
  mutating func response(to error: Error) -> Response {
    let failure = error as NSError
    guard failure.domain == SCStreamError.errorDomain,
          failure.code == SCStreamError.Code.userDeclined.rawValue else { return .failed }
    return recordDenial() ? .explain : .reminder
  }

  mutating func recordDenial() -> Bool {
    defer { denied = true }
    return !denied
  }

  static func openSettings() {
    NSWorkspace.shared.open(
      URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
  }
}

final class CaptureSession: NSObject {
  var source: ScreenSource?
  let canvas = Canvas()
  var window: CapturePanel?
  var controls: NSPanel?
  var border: NSPanel?
  var guide: ScrollGuide?
  var finishRequested = false
  var target: NSRunningApplication?
  var scrolling: ScrollImage?
  let queue = DispatchQueue(
    label: "clip.capture", qos: .userInitiated, autoreleaseFrequency: .workItem)
  var timer: Timer?
  var inFlight = false, automatic = false, finishing = false, still = 0, generation = 0
  var misses = 0
  var scrollMonitor: Any?
  var fastUntil: TimeInterval = 0
  var nextSample: TimeInterval = 0
  var firstMiss: TimeInterval?
  let state = NSTextField(labelWithString: "")
  var autoButton: NSButton?
  var escape: EventHotKeyRef?
  var busy = false
  var active: Bool { app.shot === self }

  private func explainAccess() {
    let alert = NSAlert()
    alert.messageText = L("ClipLite 没有截屏权限")
    alert.informativeText = L("请在「隐私与安全性 → 屏幕与系统录音」中启用当前的 ClipLite，然后退出并重新打开应用。")
    alert.addButton(withTitle: L("打开系统设置"))
    alert.addButton(withTitle: L("取消"))
    if alert.runModal() == .alertFirstButtonReturn { ScreenAccess.openSettings() }
  }

  func start(long: Bool) {
    // Gate retries only after a real denial. A fresh session uses ScreenCaptureKit directly.
    if app.screenAccess.denied && !CGPreflightScreenCaptureAccess() {
      cancel()
      app.notice(L("请检查截屏权限"))
      return
    }
    if #unavailable(macOS 14) {
      if !CGPreflightScreenCaptureAccess() && !CGRequestScreenCaptureAccess() {
        cancel()
        _ = app.screenAccess.recordDenial()
        app.notice(L("请检查截屏权限"))
        return
      }
    }
    guard
      let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
        ?? NSScreen.main
    else {
      cancel()
      return
    }
    let src = ScreenSource(screen)
    source = src
    target = NSWorkspace.shared.frontmostApplication
    canvas.longMode = long
    Task { @MainActor [weak self] in
      do {
        let photo = try await src.read(src.bounds)
        guard let self, self.active else { return }
        app.screenAccess = ScreenAccess()
        self.present(photo, on: screen)
      } catch {
        guard let self, self.active else { return }
        self.cancel()
        switch app.screenAccess.response(to: error) {
        case .explain: self.explainAccess()
        case .reminder: app.notice(L("请检查截屏权限"))
        case .failed: app.notice(L("截屏失败，请重试"))
        }
      }
    }
  }
  func present(_ image: CGImage, on screen: NSScreen, editor: Bool = false) {
    let p = CapturePanel(
      contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
    p.isReleasedWhenClosed = false
    p.isFloatingPanel = true
    p.hidesOnDeactivate = false
    p.level = .screenSaver
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
    p.isOpaque = true
    p.hasShadow = false
    p.isRestorable = false
    p.sharingType = .none
    p.setFrame(screen.frame, display: false)
    canvas.frame = CGRect(origin: .zero, size: screen.frame.size)
    canvas.session = self
    p.contentView = canvas
    window = p
    canvas.setPhoto(image, editor: editor)
    focus()
  }
  // Direct history actions have no editor to return to after a modal dialog.
  private func restoreEditor() {
    guard active else { return }
    if window == nil { cancel() } else { focus() }
  }

  func focus() {
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    window?.makeFirstResponder(canvas)
  }
  func cancel() {
    generation += 1
    endTracking()
    window?.orderOut(nil)
    window?.close()
    window = nil
    canvas.photo = nil
    canvas.marks = []
    canvas.redo = []
    scrolling = nil
    source = nil
    if active { app.shot = nil }
  }
  func ask(_ label: String) -> String? {
    let alert = NSAlert()
    alert.messageText = L("添加%@", label)
    let field = NSTextField(frame: NSMakeRect(0, 0, 320, 28))
    field.placeholderString = L("输入%@", label)
    alert.accessoryView = field
    alert.addButton(withTitle: L("添加"))
    alert.addButton(withTitle: L("取消"))
    alert.window.level = .screenSaver
    alert.window.initialFirstResponder = field
    let ok = alert.runModal() == .alertFirstButtonReturn
    restoreEditor()
    return ok && !field.stringValue.isEmpty ? field.stringValue : nil
  }

  // Rasterize vector overlays at the original scale and encode just once off-main.
  func export(_ consume: @escaping (Data) -> Void) {
    guard !busy, let image = canvas.output() else { return }
    busy = true
    queue.async { [weak self] in
      let data = NSMutableData()
      let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)
      if let dest { CGImageDestinationAddImage(dest, image, nil) }
      let success = dest.map { CGImageDestinationFinalize($0) } ?? false
      let bytes = data as Data
      DispatchQueue.main.async { [weak self] in
        guard let self, self.active else { return }
        self.busy = false
        if success { consume(bytes) } else { self.failure(L("无法生成 PNG")) }
      }
    }
  }
  func failure(_ message: String) {
    let alert = NSAlert()
    alert.messageText = message
    alert.window.level = .screenSaver
    alert.runModal()
    restoreEditor()
  }
  func copy() {
    export { [weak self] data in
      guard let self, self.active else { return }
      let board = app.clip.board
      board.clearContents()
      guard board.setData(data, forType: .png) else {
        self.failure(L("复制失败，请改用存储"))
        return
      }
      self.cancel()
      app.clip.poll()
      app.notice(data.count > 20_971_520 ? L("已复制，超出历史上限") : L("截屏已复制"))
    }
  }
  func save() {
    guard !canvas.selection.isEmpty, !busy else { return }
    let dialog = NSSavePanel()
    dialog.allowedContentTypes = [.png]
    dialog.nameFieldStringValue = "ClipLite-" + String(Int(Date().timeIntervalSince1970)) + ".png"
    dialog.level = .screenSaver
    guard dialog.runModal() == .OK, let url = dialog.url, active else {
      restoreEditor()
      return
    }
    export { [weak self] bytes in
      guard let self else { return }
      self.busy = true
      self.queue.async {
        let saved = (try? bytes.write(to: url, options: .atomic)) != nil
        DispatchQueue.main.async {
          guard self.active else { return }
          self.busy = false
          if saved {
            self.cancel()
            app.notice(L("截屏已保存"))
          } else {
            self.failure(L("写入失败，请检查文件夹权限和剩余空间"))
          }
        }
      }
    }
  }
  func recognize() {
    guard !busy, let image = canvas.output() else { return }
    let sequence = app.clip.board.changeCount
    busy = true
    queue.async { [weak self] in
      let request = VNRecognizeTextRequest()
      request.recognitionLevel = .accurate
      request.recognitionLanguages = ["zh-Hans", "en-US", "zh-Hant"]
      try? VNImageRequestHandler(cgImage: image).perform([request])
      let text =
        request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        ?? ""
      DispatchQueue.main.async { [weak self] in
        guard let self, self.active else { return }
        self.busy = false
        if text.isEmpty {
          self.failure(L("没有识别到文字"))
          return
        }
        let board = app.clip.board
        guard board.changeCount == sequence else {
          self.failure(L("剪贴板已变化，取消写入"))
          return
        }
        board.clearContents()
        if board.setString(text, forType: .string) {
          self.cancel()
          app.clip.poll()
          app.notice(L("文字已复制"))
        } else {
          self.failure(L("文字复制失败"))
        }
      }
    }
  }
  func pin() {
    guard let image = canvas.output(), let screen = source?.screen else { return }
    var frame = canvas.selection.offsetBy(dx: screen.frame.minX, dy: screen.frame.minY)
    if canvas.longEditor {
      let safe = screen.visibleFrame.insetBy(dx: 32, dy: 32)
      let scale = min(1, safe.width / frame.width, safe.height / frame.height)
      let w = frame.width * scale, h = frame.height * scale
      frame = NSMakeRect(safe.midX - w/2, safe.midY - h/2, w, h)
    }
    let size = frame.size
    let p = NSPanel(
      contentRect: frame,
      styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
      backing: .buffered, defer: false)
    p.titleVisibility = .hidden
    p.titlebarAppearsTransparent = true
    p.isMovableByWindowBackground = true
    p.level = .floating
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    p.aspectRatio = size
    p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let view = NSImageView(frame: CGRect(origin: .zero, size: size))
    view.image = NSImage(cgImage: image, size: size)
    view.imageScaling = .scaleProportionallyUpOrDown
    p.contentView = view
    p.delegate = app
    if app.pins.count >= 3 { app.pins.first?.close() }
    app.pins.append(p)
    cancel()
    p.orderFrontRegardless()
  }
}
extension App: NSWindowDelegate {
  func windowWillClose(_ notification: Notification) {
    if let p = notification.object as? NSPanel { pins.removeAll { $0 === p } }
  }
}
