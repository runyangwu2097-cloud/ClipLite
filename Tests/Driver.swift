import AppKit
import Carbon
import SQLite3

func answer(_ s: String = "OK") {
  print(s)
  fflush(stdout)
}
func testInput() {
  answer("READY \(NSScreen.main?.backingScaleFactor ?? 0)")
  DispatchQueue.global().async {
    while let line = readLine() {
      let parts = line.components(separatedBy: " ")
      DispatchQueue.main.async { autoreleasepool { run(parts) } }
    }
    exit(0)
  }
}

func waitUntil(_ ready: @escaping () -> Bool, _ next: @escaping () -> Void) {
  if ready() {
    next()
  } else {
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.001) { waitUntil(ready, next) }
  }
}

func run(_ a: [String]) {
  let clip = app.clip
  let b = clip.board
  switch a[0] {
  case "screen":
    do {
      try screenChecks()
      answer()
    } catch { answer("ERROR") }
  case "hotkey":
    // Use an uncommon combination only for the synchronous conflict check.
    let key = Shortcut(code: kVK_F19, modifiers: UInt32(cmdKey | shiftKey), title: "F19")
    let owner = Shortcuts(), other = Shortcuts()
    let second = Shortcut(code: kVK_F18, modifiers: key.modifiers, title: "F18")
    let ok = owner.apply([key, nil, nil]) && other.apply([second, nil, nil])
      && !other.apply([key, nil, nil]) && other.action(second.id) == 0
      && !other.apply([second, second, nil]) && other.apply([nil, second, nil])
      && other.action(second.id) == 1
    _ = owner.apply([nil,nil,nil])
    _ = other.apply([nil,nil,nil])
    answer(ok ? "OK" : "ERROR")
  case "guide":
    app.guide.testPermissions = [false, false]
    app.awaitingConsent = true
    app.welcome()
    let seen = clip.seen
    b.clearContents()
    b.setString("before consent", forType: .string)
    clip.poll()
    answer(clip.seen == seen && !clip.busy ? "OK" : "ERROR")
  case "reopenGuide":
    app.welcome()
    app.guide.testPermissions = [true, true]
    app.guide.refreshPermissions()
    let body = app.guide.contentView!
    answer(!app.awaitingConsent && body.bounds.size == NSSize(width: 540, height: 436)
      && body.subviews.allSatisfy { body.bounds.contains($0.frame) }
      && body.subviews.compactMap { $0 as? NSButton }.filter { $0.title == L("已授权") }.count == 2 ? "OK" : "ERROR")
  case "enable":
    app.welcome()
    app.guide.finish()
    answer(!app.awaitingConsent && !app.guide.isVisible && clip.seen == clip.board.changeCount ? "OK" : "ERROR")
  case "category":
    guard let p = app.panel else { answer("ERROR"); return }
    p.categories.selectedSegment = Int(a[1])!
    p.filterChanged()
    waitUntil({ p.loaded }) { answer(String(p.items.count)) }
  case "preview":
    guard let p = app.panel, p.loaded else { answer("ERROR"); return }
    let before = b.changeCount
    let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
      timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber,
      context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)!
    p.sendEvent(event)
    waitUntil({ p.detail != nil }) {
      let image = p.detail is ImagePreview
      if let preview = p.detail as? ImagePreview {
        let m = preview.viewport.magnification
        preview.zoom(1)
        guard preview.viewport.magnification > m, p.frame.width > 560 else { answer("ERROR"); return }
        preview.zoom(2)
      }
      p.sendEvent(event)
      answer(p.detail == nil && p.frame.size == NSSize(width: 560, height: 440) && before == b.changeCount ? (image ? "image" : "text") : "ERROR")
    }
  case "previewNext":
    guard let p = app.panel, p.loaded else { answer("ERROR"); return }
    p.perform(.preview, row: 0)
    waitUntil({ p.detail != nil }) {
      let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber,
        context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 125)!
      p.sendEvent(event)
      waitUntil({ p.detail != nil }) {
        let ok = p.table.selectedRow == 1 && p.detail is ImagePreview
        p.closeDetail()
        answer(ok ? "OK" : "ERROR")
      }
    }
  case "historyAction":
    guard let p = app.panel, let row = p.items.firstIndex(where: { $0.kind != "text" }),
          let menu = p.actions(for: row), let action = HistoryAction(rawValue: Int(a[1])!),
          let index = menu.items.firstIndex(where: { $0.tag == action.rawValue }) else {
      answer("ERROR"); return
    }
    menu.performActionForItem(at: index)
    if action == .edit {
      waitUntil({ app.shot?.canvas.longEditor == true }) {
        let width = app.shot?.canvas.photo?.width
        app.shot?.cancel()
        answer(width == 3840 ? "OK" : "ERROR")
      }
    } else if action == .desktop {
      waitUntil({ !app.pins.isEmpty }) {
        app.pins.first?.close()
        answer()
      }
    } else {
      waitUntil({ app.panel == nil && app.shot == nil && !clip.busy }) {
        let text = b.string(forType: .string)?.lowercased() ?? ""
        answer(text.contains("history") ? "OK" : "ERROR")
      }
    }
  case "ocrFixture":
    let image = NSImage(size: NSSize(width: 800, height: 240))
    image.lockFocus()
    NSColor.white.setFill()
    NSRect(x: 0, y: 0, width: 800, height: 240).fill()
    ("History preview" as NSString).draw(at: NSPoint(x: 40, y: 80),
      withAttributes: [.font: NSFont.systemFont(ofSize: 68), .foregroundColor: NSColor.black])
    image.unlockFocus()
    b.clearContents()
    b.setData(image.tiffRepresentation!, forType: .tiff)
    clip.poll()
    waitUntil({ !clip.busy }) { answer() }
  case "navigation":
    guard let p = app.panel else {
      answer("INTERRUPTED")
      return
    }
    let count = b.changeCount
    func press(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) {
      let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber, context: nil,
        characters: characters, charactersIgnoringModifiers: characters, isARepeat: false,
        keyCode: code)!
      p.sendEvent(event)
    }
    press(125, "")
    let moved = p.table.selectedRow == 1
    press(126, "")
    press(25, "9", .command)
    let stayed = p.table.selectedRow == 0 && p.isVisible
    press(53, "")
    answer(moved && stayed && !p.isVisible && b.changeCount == count ? "OK" : "ERROR")
  case "sleep":
    app.suspend()
    answer()
  case "wake":
    app.resume()
    answer()
  case "quit":
    b.releaseGlobally()
    exit(0)
  case "show", "search", "page":
    let start = DispatchTime.now().uptimeNanoseconds
    if a[0] == "show" { app.toggle() }
    guard let p = app.panel else {
      answer("INTERRUPTED")
      return
    }
    if a[0] == "search" {
      p.search.stringValue = a[1]
      p
        .controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }
    if a[0] == "page" {
      guard p.search.stringValue.isEmpty else {
        answer("INTERRUPTED")
        return
      }
      p.offset = Int(a[1])!
      p.reload()
    }
    waitUntil({ p.loaded || app.panel !== p }) {
      guard p.loaded else {
        answer("INTERRUPTED")
        return
      }
      p.displayIfNeeded()
      CATransaction.flush()
      guard app.panel === p, p.loaded, p.isVisible,
        a[0] != "page" || p.search.stringValue.isEmpty,
        a[0] != "search" || p.search.stringValue == a[1]
      else {
        answer("INTERRUPTED")
        return
      }
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      answer("\(elapsed) \(p.items.count) \(p.items.first?.id ?? "-")")
    }
  case "close":
    app.panel?.dismiss()
    answer()
  case "hover":
    guard let p = app.panel,
      let row = p.table.rowView(atRow: 2, makeIfNecessary: true) as? HoverRow
    else { answer("ERROR"); return }
    row.hovered = true
    answer()
  case "paging":
    guard let p = app.panel else { answer("INTERRUPTED"); return }
    if !p.arrows[1].isEnabled {
      let row = p.table.selectedRow
      p.later()
      guard p.loaded, p.table.selectedRow == row else { answer("ERROR"); return }
    }
    answer(p.arrows.map { $0.isEnabled ? "1" : "0" }.joined())
  case "light", "dark":
    app.panel?.appearance = NSAppearance(named: a[0] == "dark" ? .darkAqua : .aqua)
    answer()
  case "language":
    let settings = app.settings
    let previous = settings.fields.map(\.stringValue)
    let choice = Language(rawValue: a[1])!
    let popup = settings.language
    popup.selectItem(at: Language.allCases.firstIndex(of: choice)!)
    popup.sendAction(popup.action!, to: popup.target)
    let english = Language.current == .english
    let pause = app.status.menu!.items[1]
    let expected = clip.paused ? (english ? "Resume History" : "恢复采集")
      : (english ? "Pause History" : "暂停采集")
    guard settings.fields.map(\.stringValue) == previous,
          settings.title == (english ? "ClipLite Settings" : "ClipLite 设置"),
          app.historyItem?.title == (english ? "Clipboard History" : "剪贴板历史"),
          pause.title == expected, Language.choice == choice else { answer("ERROR"); return }
    answer(Language.current.rawValue)
  case "layout":
    if a[1] == "history" {
      guard let p = app.panel, p.isVisible else { answer("INTERRUPTED"); return }
      let hints = p.contentView!.subviews.compactMap { $0 as? NSTextField }
        .filter { $0.frame.minY < 35 }
      guard hints.count == 5, hints.allSatisfy({ $0.frame.maxX < p.arrows[0].frame.minX }),
            p.search.placeholderString == (Language.current == .english ? "Search clipboard" : "搜索剪贴板")
      else { answer("ERROR"); return }
    } else {
      guard app.settings.isVisible else { answer("INTERRUPTED"); return }
      let settings = app.settings.contentView!
      for case let control as NSControl in settings.subviews {
        if !settings.bounds.contains(control.frame) || control.fittingSize.width > control.frame.width + 1 {
          answer("overflow \(control.className) \(control.frame) \(control.fittingSize.width)")
          return
        }
      }
    }
    answer()
  case "closeSettings":
    app.settings.close()
    answer()
  case "settings":
    app.preferences()
    answer()
  case "shot":
    if !app.guide.isVisible && app.panel == nil && !app.settings.isVisible { answer("INTERRUPTED"); return }
    let view = (app.guide.isVisible ? app.guide.contentView : app.panel?.contentView ?? app.settings.contentView)!

    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try! rep.representation(using: .png, properties: [:])!
      .write(to: root.appendingPathComponent("shot.png"))
    answer()
  case "pressure":
    previews.pressure = true
    previews.purge()
    answer(String(previews.cost))
  case "normal":
    previews.pressure = false
    answer()
  case "paste", "click":
    let n = b.changeCount
    guard let p = app.panel, p.loaded, !p.items.isEmpty else {
      answer("INTERRUPTED")
      return
    }
    if a[0] == "click" {
      p.displayIfNeeded()
      let rect = p.table.rect(ofRow: 0)
      let pos = p.table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
      func mouse(_ type: NSEvent.EventType) -> NSEvent {
        NSEvent.mouseEvent(
          with: type, location: pos, modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber,
          context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
      }
      NSApp.postEvent(mouse(.leftMouseUp), atStart: true)
      p.sendEvent(mouse(.leftMouseDown))
    } else {
      let enter = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: [],
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: p.windowNumber, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36)!
      p.sendEvent(enter)
    }
    guard app.panel == nil, clip.lastSelection == .paste else {
      answer("ERROR")
      return
    }
    waitUntil({ b.changeCount != n }) {
      clip.poll()
      answer(clip.busy ? "ERROR" : "OK")
    }
  case "privacy":
    for marker in [
      "org.nspasteboard.TransientType", "com.agilebits.onepassword",
      "org.nspasteboard.ConcealedType",
    ] {
      b.clearContents()
      b.setData(Data(), forType: .init(marker))
      b.setString("synthetic", forType: .string)
      clip.poll()
      if clip.busy {
        answer("ERROR")
        return
      }
    }
    b.clearContents()
    b.setString("", forType: .string)
    clip.poll()
    if clip.busy {
      answer("ERROR")
      return
    }
    b.clearContents()
    b.setData(Data([1]), forType: .init("test.unsupported"))
    clip.poll()
    answer(clip.busy ? "ERROR" : "OK")
  case "verifyText":
    let editor = NSTextView()
    editor.isRichText = false
    let success = editor.readSelection(from: b, type: .string)
    answer(success && editor.string == "第一行\n  let a = 42\t🌿" ? "OK" : "ERROR")
  case "verifyImage":
    let image = NSImage(pasteboard: b)
    let original = try! Data(contentsOf: root.appendingPathComponent("input"))
    answer(
      image?.representations.first?.pixelsWide == 3840
        && image?.representations.first?.pixelsHigh == 2160 && b.data(forType: .png) == original
        ? "OK" : "ERROR")
  case "rapid":
    guard let panel = app.panel else {
      answer("ERROR")
      return
    }
    for query in ["Swift", "中文", "func", "test_9999()"] {
      panel.search.stringValue = query
      panel.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }
    waitUntil({ panel.loaded || app.panel == nil }) {
      answer(panel.items.first?.title.contains("test_9999()") == true ? "OK" : "ERROR")
    }
  case "lock":
    app.sleepNow()
    answer()
  case "unlock":
    app.wakeNow()
    answer()
  case "pause":
    clip.paused.toggle()
    clip.reset()
    answer()
  case "text", "multiline", "png", "secret", "burst", "race":
    for i in 0..<(a[0] == "burst" ? 100 : 1) {
      b.clearContents()
      if a[0] == "png" {
        _ = b.setData(
          try! Data(contentsOf: root.appendingPathComponent(a[1]), options: .mappedIfSafe),
          forType: .png
        )
        _ = b.setString("fallback", forType: .string)
      } else {
        if a[0] == "secret" { b.setData(Data(), forType: .init("org.nspasteboard.ConcealedType")) }
        b.setString(
          a[0] == "multiline" ? "第一行\n  let a = 42\t🌿" : a[0] == "burst" ? "burst\(i)" : a[1],
          forType: .string)
      }
    }
    clip.poll()
    if a[0] == "race" {
      worker.async {
        try! store.sql("DELETE FROM items")
        try! store.collect()
      }
    }
    waitUntil({ !clip.busy }) {
      worker.async { answer(try! store.sql("SELECT count(*) FROM items")) }
    }
  case "clear":
    app.dropWindow()
    worker.async {
      do { try databaseTest(a) } catch { answer("ERROR") }
    }
  case "scroll":
    guard let p = app.panel
    else {
      answer("INTERRUPTED")
      return
    }
    for i in 0..<p.items.count {
      p.select(i)
      p.displayIfNeeded()
    }
    worker.async { DispatchQueue.main.async { answer() } }
  default:
    worker.async {
      do { try databaseTest(a) } catch { answer("ERROR") }
    }
  }
}

func databaseTest(_ a: [String]) throws {
  switch a[0] {
  case "count":
    try answer(store.sql("SELECT count(*) FROM items"))
    return
  case "clear":
    try store.sql("DELETE FROM items")
    try store.collect()
    store.releaseMemory()
  case "pin": try store.sql("UPDATE items SET pin=1 WHERE id=(SELECT max(id) FROM items)")
  case "ordinary":
    try store.sql("DELETE FROM items WHERE pin=0")
    try store.collect()
  case "fixture":
    store.limits[0] = 10000
    try store.sql("BEGIN")
    for i in 1...10000 {
      let body = "中文 func test_\(i)() Swift"
      try store.sql(
        "INSERT INTO items(kind,hash,stamp,size,title,body) VALUES('text',?,?,?,?,?)",
        [
          digest(Data(body.utf8), "text"),
          String(Date().timeIntervalSince1970),
          String(body.utf8.count),
          body,
          body,
        ]
      )
    }
    try store.sql("COMMIT")
  case "unit":
    func check(_ value: Bool) throws { if !value { throw Failure.invalid } }
    store.limits = [2, 100, 1, 3, 1]
    try store.record(Data("ABC".utf8), now: 1)
    try store.record(Data("AXBC".utf8), now: 1)
    try check(store.page().first?.title == "AXBC")
    try check(store.page("abc").first?.title == "ABC")
    try store.record(Data("ABC".utf8), now: 2)
    try check(store.page().count == 2 && store.page().first?.title == "ABC")
    try store.record(Data("中文".utf8), now: 3)
    try check(store.page("AXBC").isEmpty)
    try store.clean(86402)
    try check(store.page().count == 1)
    try store.record(Data(repeating: 65, count: 1_048_576), now: 86403)
    try store.sql("UPDATE items SET pin=1")
    do {
      try store.record(Data([66]), now: 86404)
      throw Failure.invalid
    } catch Failure.limit {}
    try check(store.page().first?.pinned == true)
    try store.sql("DELETE FROM items")
    try Data([0]).write(to: file("99999"))
    try store.recover()
    try check(!FileManager.default.fileExists(atPath: file("99999").path))
    store.limits = defaults
    try store.record(Data("a_b%!".utf8), now: 1000)
    try check(store.page("_b%!").count == 1)
    try store.sql("UPDATE items SET pin=1")
    try store.record(Data("a_b%!".utf8), now: 1001)
    try check(store.page().first?.pinned == true)
    try store.sql("DELETE FROM items")
    try store.sql("PRAGMA query_only=ON")
    do {
      try store.record(Data("fail".utf8))
      throw Failure.invalid
    } catch Failure.disk {}
    try store.sql("PRAGMA query_only=OFF")
    try check(store.page().isEmpty)
  default: throw Failure.invalid
  }
  answer()
}
