import AppKit
import ImageIO

enum HistoryAction: Int {
  case preview, copy, pin, delete, recognize, edit, save, desktop
}

final class HistoryTable: NSTableView {
  override func menu(for event: NSEvent) -> NSMenu? {
    let index = row(at: convert(event.locationInWindow, from: nil))
    return (window as? Panel)?.actions(for: index)
  }
}

extension Panel {
  func actions(for row: Int) -> NSMenu? {
    guard loaded, items.indices.contains(row) else { return nil }
    select(row)
    let entry = items[row]
    let menu = NSMenu()
    func add(_ key: String, _ action: HistoryAction) {
      let item = menu.addItem(withTitle: L(key), action: #selector(runAction(_:)), keyEquivalent: "")
      item.tag = action.rawValue
      item.representedObject = entry.id
      item.target = self
    }
    add("预览", .preview)
    add("复制", .copy)
    if entry.kind != "text" {
      menu.addItem(.separator())
      add("提取文字", .recognize)
      add("编辑图片", .edit)
      add("贴到桌面", .desktop)
      add("存储 PNG", .save)
    }
    menu.addItem(.separator())
    add(entry.pinned ? "取消固定" : "固定", .pin)
    add("删除", .delete)
    return menu
  }

  @objc private func runAction(_ sender: NSMenuItem) {
    guard let action = HistoryAction(rawValue: sender.tag), let id = sender.representedObject as? String,
          let row = items.firstIndex(where: { $0.id == id }) else { return }
    perform(action, row: row)
  }

  func perform(_ action: HistoryAction, row: Int) {
    guard loaded, items.indices.contains(row) else { return }
    let entry = items[row]
    switch action {
    case .copy: choose(row, action: .copy)
    case .pin, .delete:
      let query = action == .pin ? "UPDATE items SET pin=1-pin WHERE id=?" : "DELETE FROM items WHERE id=?"
      worker.async {
        do {
          try store.sql(query, [entry.id])
          try store.clean()
        } catch { DispatchQueue.main.async { app.notice(L("操作失败")) } }
      }
      reload()
    default:
      requestID += 1
      let request = requestID
      let sequence = app.clip.board.changeCount
      worker.async { [weak self] in
        let payload = try? store.payload(entry)
        let text = entry.kind == "text" ? payload.map { String(decoding: $0, as: UTF8.self) } : nil
        let image = text == nil ? payload.flatMap { historyImage($0) } : nil
        DispatchQueue.main.async {
          guard let self, app.panel === self, self.requestID == request,
                !app.clip.locked, !app.clip.sleeping else { return }
          guard text != nil || image != nil else { app.notice(L("原记录不可读")); return }
          if action == .preview {
            self.showDetail(text, image)
            return
          }
          guard let image, let screen = self.screen, app.shot == nil else { return }
          if action == .recognize && app.clip.board.changeCount != sequence {
            app.notice(L("剪贴板已变化，取消写入"))
            return
          }
          self.dismiss()
          let session = CaptureSession()
          app.shot = session
          session.source = ScreenSource(screen)
          if action == .edit {
            session.present(image, on: screen, editor: true)
            return
          }
          session.canvas.frame = CGRect(origin: .zero, size: screen.frame.size)
          session.canvas.setPhoto(image, editor: true)
          switch action {
          case .desktop: session.pin()
          case .save: session.save()
          case .recognize: session.recognize()
          default: session.cancel()
          }
        }
      }
    }
  }

  @objc func closeDetail() {
    requestID += 1
    if let detail {
      detail.removeFromSuperview()
      if let image = detail as? ImagePreview {
        setFrame(image.originalFrame, display: true)
        makeFirstResponder(search)
      }
      previewHint.stringValue = search.stringValue.isEmpty ? L("空格预览") : L("⌥空格预览")
      previewHint.sizeToFit()
    }
    detail = nil
    scroll.isHidden = false
  }

  private func showDetail(_ text: String?, _ image: CGImage?) {
    closeDetail()
    previewHint.stringValue = L("空格关闭")
    previewHint.sizeToFit()
    if let image {
      let preview = ImagePreview(image, panel: self)
      detail = preview
      contentView?.addSubview(preview)
      return
    }
    let view = NSView(frame: scroll.frame)
    detail = view
    scroll.isHidden = true
    contentView?.addSubview(view)
    let area = NSMakeRect(10, 3, view.bounds.width - 50, view.bounds.height - 6)
    if let text {
      let container = NSTextView.scrollableTextView()
      container.frame = area
      container.drawsBackground = false
      let field = container.documentView as! NSTextView
      field.isEditable = false
      field.drawsBackground = false
      field.font = .monospacedSystemFont(ofSize: 14, weight: .regular)
      field.textContainerInset = NSSize(width: 2, height: 6)
      field.string = text
      view.addSubview(container)
    }
    let close = NSButton(image: NSImage(systemSymbolName: "xmark.circle.fill",
      accessibilityDescription: L("关闭预览"))!, target: self, action: #selector(closeDetail))
    close.isBordered = false
    close.frame = NSMakeRect(view.bounds.width - 36, view.bounds.height - 32, 28, 28)
    view.addSubview(close)
  }
}

// Original bytes have already passed the store's size and digest checks.
private func historyImage(_ data: Data) -> CGImage? {
  guard let source = CGImageSourceCreateWithData(data as CFData, nil),
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
        let width = props[kCGImagePropertyPixelWidth] as? Int,
        let height = props[kCGImagePropertyPixelHeight] as? Int,
        width > 0, height > 0, width <= 33_000_000 / height else { return nil }
  return CGImageSourceCreateThumbnailAtIndex(source, 0, [
    kCGImageSourceCreateThumbnailFromImageAlways: true,
    kCGImageSourceCreateThumbnailWithTransform: true,
    kCGImageSourceThumbnailMaxPixelSize: max(width, height),
    kCGImageSourceShouldCacheImmediately: true
  ] as CFDictionary)
}
