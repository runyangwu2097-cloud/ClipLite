import AppKit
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
  case "quit":
    b.releaseGlobally()
    exit(0)
  case "show", "search", "page":
    let start = DispatchTime.now().uptimeNanoseconds
    if a[0] == "show" { app.toggle() }
    guard let p = app.panel else {
      answer("ERROR")
      return
    }
    if a[0] == "search" {
      p.search.stringValue = a[1]
      p
        .controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }
    if a[0] == "page" {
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
      let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1e6
      answer("\(elapsed) \(p.items.count) \(p.items.first?.id ?? "-")")
    }
  case "close":
    app.panel?.dismiss()
    answer()
  case "dark":
    app.panel?.appearance = NSAppearance(named: .darkAqua)
    answer()
  case "settings":
    app.preferences()
    answer()
  case "shot":
    let view = (app.panel?.contentView ?? app.settings.contentView)!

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
  case "paste":
    let n = b.changeCount
    app.panel!.choose(0)
    waitUntil({ b.changeCount != n }) {
      clip.poll()
      answer(clip.busy ? "ERROR" : "OK")
    }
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
      do { try databaseTest(a) } catch {answer("ERROR")}
    }
  case "scroll":
    guard let p = app.panel
    else {
      answer("ERROR")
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
  default: throw Failure.invalid
  }
  answer()
}
