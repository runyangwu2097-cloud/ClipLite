import AppKit

final class HoverRow: NSTableRowView {
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    for area in trackingAreas where area.owner as? HoverRow === self { removeTrackingArea(area) }
    addTrackingArea(
      NSTrackingArea(
        rect: .zero,
        options: [.activeInKeyWindow, .inVisibleRect, .mouseEnteredAndExited],
        owner: self,
        userInfo: nil
      ))
  }

  var hovered = false { didSet { needsDisplay = true } }
  override func mouseEntered(with _: NSEvent) { hovered = true }
  override func mouseExited(with _: NSEvent) { hovered = false }
  override func drawBackground(in _: NSRect) {
    if hovered && !isSelected { fillRow(.labelColor.withAlphaComponent(0.06)) }
  }
  override func drawSelection(in _: NSRect) {
    fillRow(.controlAccentColor.withAlphaComponent(0.2))
  }
  private func fillRow(_ color: NSColor) {
    color.setFill()
    NSBezierPath(roundedRect: bounds.insetBy(dx: 2, dy: 1), xRadius: 7, yRadius: 7).fill()
  }
}

final class Panel: NSPanel, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
  func tableView(_ tableView: NSTableView, rowViewForRow _: Int) -> NSTableRowView? {
    let key = NSUserInterfaceItemIdentifier("hover")
    let r = tableView.makeView(withIdentifier: key, owner: self) as? HoverRow ?? HoverRow()
    r.identifier = key
    r.hovered = false
    return r
  }

  func tableView(_: NSTableView, didRemove rowView: NSTableRowView, forRow _: Int) {
    if let c =
      rowView
      .view(atColumn: 0) as? NSTableCellView
    {
      c.textField?.stringValue = ""
      c.imageView?.identifier = nil
      c.imageView?.image = nil
    }
  }

  override var canBecomeKey: Bool { true }
  let search = NSSearchField(), table = HistoryTable(), scroll = NSScrollView()
  let categories = NSSegmentedControl(labels: [L("全部"), L("已固定"), L("文字"), L("图片分类"), L("链接")],
    trackingMode: .selectOne, target: nil, action: nil)
  let previewHint = NSTextField(labelWithString: "")
  var detail: NSView?
  var requestID = 0
  let empty = NSTextField(labelWithString: "")
  var items = [Entry](), offset = 0, ticket = 0
  var target: NSRunningApplication?
  private let backdrop = NSVisualEffectView()
  private func configure() {
    isReleasedWhenClosed = false
    level = .floating
    hasShadow = true
    isOpaque = false
    backgroundColor = .clear
    collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
    let box = NSView(frame: NSMakeRect(0, 0, 560, 440))
    backdrop.frame = box.bounds
    box.addSubview(backdrop)
    backdrop.blendingMode = .behindWindow
    backdrop.material = .menu
    backdrop.state = .active
    // Mask the compositor's backdrop and window shadow together, without a second layer edge.
    let mask = NSImage(size: NSSize(width: 43, height: 43), flipped: false) { bounds in
      NSColor.black.setFill()
      NSBezierPath(roundedRect: bounds, xRadius: 20, yRadius: 20).fill()
      return true
    }
    mask.capInsets = NSEdgeInsets(top: 21, left: 21, bottom: 21, right: 21)
    mask.resizingMode = .stretch
    backdrop.maskImage = mask
    contentView = box
    let lens = NSImageView(frame: NSMakeRect(21, 396, 21, 21))
    lens.image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: nil)?
      .withSymbolConfiguration(.init(pointSize: 17, weight: .medium))
    lens.contentTintColor = .secondaryLabelColor
    box.addSubview(lens)
    (search.cell as? NSSearchFieldCell)?.searchButtonCell = nil
    search.frame = NSMakeRect(50, 390, 492, 29)
    search.controlSize = .large
    search.font = .systemFont(ofSize: 18)
    search.isBezeled = false
    search.isBordered = false
    search.drawsBackground = false
    search.focusRingType = .none
    search.setAccessibilityLabel(L("搜索剪贴板"))
    let divider = NSBox.separator()
    divider.frame = NSMakeRect(17, 375, 526, 5)
    box.addSubview(divider)
    search.placeholderString = L("搜索剪贴板")
    search.delegate = self
    box.addSubview(search)
    categories.frame = NSMakeRect(15, 337, 530, 30)
    categories.segmentDistribution = .fillEqually
    categories.selectedSegment = 0
    categories.target = self
    categories.action = #selector(filterChanged)
    box.addSubview(categories)
    scroll.frame = NSMakeRect(10, 40, 540, 290)
    scroll.hasVerticalScroller = true
    scroll.borderType = .noBorder
    scroll.drawsBackground = false
    scroll.contentView.drawsBackground = false
    scroll.scrollerStyle = .overlay
    scroll.autohidesScrollers = true
    let col = NSTableColumn(identifier: .init("item"))
    col.width = 540
    table.addTableColumn(col)
    table.headerView = nil
    table.rowHeight = 40
    table.backgroundColor = .clear
    table.style = .plain
    table.selectionHighlightStyle = .regular
    table.intercellSpacing = NSSize(width: 0, height: 1)
    table.delegate = self
    table.dataSource = self
    table.target = self
    table.action = #selector(clickRow)
    scroll.documentView = table
    box.addSubview(scroll)
    empty.frame = NSMakeRect(0, 202, 560, 30)
    empty.alignment = .center
    empty
      .textColor = .secondaryLabelColor
    box.addSubview(empty)
    var x: CGFloat = 22
    for (index, text) in [L("点击或 ↩ 粘贴"), L("⌘C 复制"), L("⌘P 固定"), L("⌘⌫ 删除"), L("空格预览")].enumerated() {
      let hint = index == 4 ? previewHint : NSTextField(labelWithString: text)
      hint.stringValue = text
      hint.font = .systemFont(ofSize: 12, weight: index == 0 ? .medium : .regular)
      hint.textColor = index == 0 ? .labelColor : .secondaryLabelColor
      hint.sizeToFit()
      hint.setFrameOrigin(NSPoint(x: x, y: floor(21 - hint.frame.height / 2)))
      box.addSubview(hint)
      x = hint.frame.maxX + 15
    }
    let back = NSButton(
      image: NSImage(systemSymbolName: "chevron.left", accessibilityDescription: L("上一页"))!,
      target: self,
      action: #selector(earlier)
    )
    let next = NSButton(
      image: NSImage(systemSymbolName: "chevron.right", accessibilityDescription: L("下一页"))!,
      target: self,
      action: #selector(later)
    )
    for (i, button) in [back, next].enumerated() {
      button.isBordered = false
      button.frame = NSMakeRect(
        CGFloat(480 + 32 * i),
        8,
        28,
        26
      )
      box.addSubview(button)
      arrows.append(button)
    }
  }
  func present() {
    target = NSWorkspace.shared.frontmostApplication
    if arrows.isEmpty { configure() }
    backdrop.alphaValue = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 1 : 0.95
    if let f = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })?
      .visibleFrame
    {
      setFrameOrigin(NSMakePoint(f.midX - 280, f.midY - 220))
    }
    NSApp.activate(ignoringOtherApps: true)
    makeKeyAndOrderFront(nil)
    makeFirstResponder(search)
    reload()
  }

  override func resignKey() {
    super.resignKey()
    if app.panel === self { dismiss() }
  }
  @objc func filterChanged() {
    offset = 0
    last = false
    makeFirstResponder(search)
    reload()
  }

  func dismiss() {
    closeDetail()
    categories.selectedSegment = 0
    cancellation?.cancel()
    pending?.cancel()
    ticket += 1
    app.windowDidHide()
    orderOut(nil)
    items = []
    table.reloadData()
    previews.purge()
    target = nil
    search.abortEditing()
    search.stringValue = ""
    undoManager?.removeAllActions()
    empty.isHidden = true
    last = false
    offset = 0
    pending = nil
    cancellation = nil
    loaded = false
  }

  func controlTextDidChange(_: Notification) {
    guard app.panel === self else { return }
    offset = 0
    reload()
  }
  var arrows = [NSButton]()
  var last = false
  @objc func earlier() {
    if loaded, offset >= Store.pageSize {
      offset -= Store.pageSize
      last = true
      reload()
    }
  }
  @objc func later() {
    if loaded, arrows[1].isEnabled {
      offset += Store.pageSize
      reload()
    }
  }
  var loaded = false
  var cancellation: Progress?
  var pending: DispatchWorkItem?
  func reload() {
    closeDetail()
    previewHint.stringValue = search.stringValue.isEmpty ? L("空格预览") : L("⌥空格预览")
    previewHint.sizeToFit()
    let category = HistoryFilter(rawValue: categories.selectedSegment) ?? .all
    loaded = false
    ticket += 1
    let t = ticket
    let q = search.stringValue
    let o = offset
    pending?.cancel()
    cancellation?.cancel()
    let token = Progress(totalUnitCount: 1)
    cancellation = token
    let task = DispatchWorkItem { [weak self] in
      let rows = try? store.page(q, o, lookAhead: true, category: category, cancellation: token)
      DispatchQueue.main.async { [weak self] in
        guard let self, self.ticket == t else { return }
        if rows?.isEmpty == true, o > 0 {
          self.offset -= Store.pageSize
          self.last = true
          self.reload()
          return
        }
        self.loaded = true
        self.items = Array((rows ?? []).prefix(Store.pageSize))
        self.table.reloadData()
        self
          .select(self.last ? self.items.count - 1 : 0)
        self.last = false
        self.arrows[0]
          .isEnabled = o > 0
        self.arrows[1].isEnabled = (rows?.count ?? 0) > Store.pageSize
        self.empty.stringValue = rows == nil ? L("读取失败") : q.isEmpty && category == .all ? L("还没有复制记录") : L("没有匹配的记录")
        self.empty.isHidden = !self.items.isEmpty
      }
    }
    pending = task
    worker.async(execute: task)
  }

  func select(_ n: Int) {
    guard items.indices.contains(n) else { return }
    if detail != nil { closeDetail() } else { requestID += 1 }
    table.selectRowIndexes(IndexSet(integer: n), byExtendingSelection: false)
    table.scrollRowToVisible(n)
  }

  func numberOfRows(in _: NSTableView) -> Int { items.count }
  func tableView(_ tv: NSTableView, viewFor _: NSTableColumn?, row: Int) -> NSView? {
    let key = NSUserInterfaceItemIdentifier("cell")
    let cell =
      tv.makeView(withIdentifier: key, owner: self) as? NSTableCellView ?? NSTableCellView()
    if cell.identifier == nil {
      cell.identifier = key
      let icon = NSImageView(frame: NSMakeRect(10, 5, 32, 30))
      cell.addSubview(icon)
      cell.imageView = icon
      let title = NSTextField(labelWithString: "")
      title.frame = NSMakeRect(52, 9, 366, 22)
      title
        .font = .systemFont(ofSize: 15)
      title.lineBreakMode = .byTruncatingTail
      cell
        .addSubview(title)
      cell.textField = title
      let time = NSTextField(labelWithString: "")
      time.frame = NSMakeRect(427, 10, 82, 19)
      time
        .alignment = .right
      time.textColor = .secondaryLabelColor
      time.tag = 8
      cell.addSubview(time)
    }
    let item = items[row]
    let link = ["http://", "https://"].contains { item.title.lowercased().hasPrefix($0) }
    // Earlier versions stored a Chinese prefix with the pixel dimensions.
    let dimensions = item.title.hasPrefix("图片   ") ? String(item.title.dropFirst(5)) : item.title
    let display = item.kind == "text" ? item.title : L("图片") + "   " + dimensions
    cell.textField?.stringValue = display
    if item.pinned, let pin = NSImage(systemSymbolName: "pin.fill", accessibilityDescription: L("已固定"))
    {
      let attachment = NSTextAttachment()
      attachment
        .image = pin
      let label = NSMutableAttributedString(attachment: attachment)
      label.append(NSAttributedString(string: "  " + display))
      cell.textField?.attributedStringValue = label
    }
    cell.imageView?.image = NSImage(
      systemSymbolName: link ? "link" : "text.alignleft",
      accessibilityDescription: nil
    )
    cell.imageView?.identifier = nil
    if item.kind != "text", let icon = cell.imageView {
      icon.image = NSImage(
        systemSymbolName: "photo",
        accessibilityDescription: nil
      )
      previews.load(item.id, icon)
    }
    let age = max(0, Int(Date().timeIntervalSince1970 - item.time))
    (cell.viewWithTag(8) as? NSTextField)?
      .stringValue =
      age < 60
      ? L("刚刚")
      : age < 3600 ? L("%d 分钟前", age / 60) : age < 86400 ? L("%d 小时前", age / 3600) : L("%d 天前", age / 86400)
    return cell
  }

  @objc func clickRow() { choose(table.clickedRow) }
  func choose(_ index: Int, action: Clipboard.Selection = .paste) {
    guard loaded, items.indices.contains(index) else { return }
    let entry = items[index]
    let destination = target
    dismiss()
    // Restore the insertion point before waiting for disk I/O. Never reclaim focus later.
    if !isolated, action == .paste, let destination, !destination.isTerminated,
       destination != .current, NSWorkspace.shared.frontmostApplication == .current {
      destination.activate(options: [])
    }
    app.clip.select(entry, action: action, target: destination)
  }

  override func sendEvent(_ e: NSEvent) {
    if detail == nil, e.type == .scrollWheel, e.momentumPhase.isEmpty, e.phase != .changed {
      if e.scrollingDeltaY < 0, scroll.contentView.bounds.maxY >= table.bounds.maxY - 1 {
        later()
        return
      }
      if e.scrollingDeltaY > 0, scroll.contentView.bounds.minY <= 0 {
        earlier()
        return
      }
    }
    guard e.type == .keyDown,
      (search.currentEditor() as? NSTextView)?.hasMarkedText() != true
    else {
      super.sendEvent(e)
      return
    }
    let n = table.selectedRow
    let flags = e.modifierFlags.intersection([.command, .control, .option, .shift])
    if e.keyCode == 49 && (flags == .option || (flags.isEmpty && (search.stringValue.isEmpty || detail != nil))) {
      if !e.isARepeat {
        if detail != nil { closeDetail() } else { perform(.preview, row: n) }
      }
      return
    }
    if let preview = detail as? ImagePreview, flags.contains(.command) {
      switch e.keyCode {
      case 27, 78: preview.zoom(0); return
      case 24, 69: preview.zoom(1); return
      case 29, 82: preview.zoom(2); return
      default: break
      }
    }
    if detail != nil {
      if e.keyCode == 53 { closeDetail(); makeFirstResponder(search); return }
      if flags.isEmpty && (e.keyCode == 125 || e.keyCode == 126) {
        let row = n + (e.keyCode == 125 ? 1 : -1)
        if items.indices.contains(row) {
          select(row)
          perform(.preview, row: row)
        }
        return
      }
    }
    if e.modifierFlags.contains(.command) {
      if let i = Int(e.charactersIgnoringModifiers ?? ""), (1...9).contains(i) {
        choose(i - 1)
        return
      }
      if e.keyCode == 8, (search.currentEditor()?.selectedRange.length ?? 0) == 0 {
        choose(n, action: .copy)
        return
      }
      if loaded, [35, 51].contains(e.keyCode), items.indices.contains(n) {
        perform(e.keyCode == 35 ? .pin : .delete, row: n)
        return
      }
    }
    switch e.keyCode {
    case 53: dismiss()
    case 36, 76: choose(n)
    case 125: if n == Store.pageSize - 1 { later() } else { select(n + 1) }
    case 126: if n == 0, offset > 0 { earlier() } else { select(n - 1) }
    default: super.sendEvent(e)
    }
  }

  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
      let editor = search.currentEditor()
    {
      switch event.charactersIgnoringModifiers {
      case "a": editor.selectAll(nil)
      case "v": editor.paste(nil)
      case "c": editor.copy(nil)
      case "x": editor.cut(nil)
      default: return super.performKeyEquivalent(with: event)
      }
      return true
    }
    return super.performKeyEquivalent(with: event)
  }
}
