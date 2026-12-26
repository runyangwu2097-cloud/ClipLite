import AppKit
import Carbon

struct Shortcut: Hashable {
  let code: Int
  let modifiers: UInt32
  let title: String
  var id: UInt32 { modifiers << 8 | UInt32(code) }
  var mask: NSEvent.ModifierFlags {
    modifiers == UInt32(cmdKey | shiftKey) ? [.command, .shift] : [.command, .control]
  }
  static let options: [Shortcut] = {
    let codes = [kVK_ANSI_A,kVK_ANSI_B,kVK_ANSI_C,kVK_ANSI_D,kVK_ANSI_E,kVK_ANSI_F,
      kVK_ANSI_G,kVK_ANSI_H,kVK_ANSI_I,kVK_ANSI_J,kVK_ANSI_K,kVK_ANSI_L,kVK_ANSI_M,
      kVK_ANSI_N,kVK_ANSI_O,kVK_ANSI_P,kVK_ANSI_Q,kVK_ANSI_R,kVK_ANSI_S,kVK_ANSI_T,
      kVK_ANSI_U,kVK_ANSI_V,kVK_ANSI_W,kVK_ANSI_X,kVK_ANSI_Y,kVK_ANSI_Z]
    return [(shiftKey,"⇧⌘"),(controlKey,"⌃⌘")].flatMap { modifier, prefix in
      zip(codes, "ABCDEFGHIJKLMNOPQRSTUVWXYZ").map {
        Shortcut(code: $0, modifiers: UInt32(cmdKey | modifier), title: prefix + String($1))
      }
    }
  }()
  static func load(_ defaults: UserDefaults) -> [Shortcut?] {
    let legacy = Array("CVBHJKLMY")
    let index = defaults.integer(forKey: "shortcut")
    let letter = legacy.indices.contains(index) ? legacy[index] : "C"
    let fallback = ["⇧⌘" + String(letter), "⌃⌘A", "⌃⌘X"]
    let saved = defaults.stringArray(forKey: "shortcuts")
    return (saved?.count == 3 ? saved! : fallback).map { title in
      options.first { $0.title == title }
    }
  }
}

final class Shortcuts {
  var choices = Shortcut.load(.standard)
  private var active = [Shortcut: EventHotKeyRef]()
  var items = [NSMenuItem]()

  private func acquire(_ key: Shortcut) -> EventHotKeyRef? {
    var ref: EventHotKeyRef?
    let result = RegisterEventHotKey(UInt32(key.code), key.modifiers,
      EventHotKeyID(signature: 0x434C_4950, id: key.id), GetApplicationEventTarget(), 0, &ref)
    return result == noErr ? ref : nil
  }

  func start() {
    for case let key? in choices where active[key] == nil { active[key] = acquire(key) }
    update()
  }

  // Keep old registrations until all new combinations succeed, including swaps.
  func apply(_ next: [Shortcut?]) -> Bool {
    let keys = next.compactMap { $0 }
    guard Set(keys).count == keys.count else { return false }
    var staged = [Shortcut: EventHotKeyRef]()
    for key in keys where active[key] == nil {
      guard let ref = acquire(key) else {
        for ref in staged.values { UnregisterEventHotKey(ref) }
        return false
      }
      staged[key] = ref
    }
    for key in Array(active.keys) where !keys.contains(key) {
      if let ref = active.removeValue(forKey: key) { UnregisterEventHotKey(ref) }
    }
    active.merge(staged) { old, _ in old }
    choices = next
    update()
    return true
  }

  func action(_ id: UInt32) -> Int? {
    choices.firstIndex { $0?.id == id && $0.flatMap { active[$0] } != nil }
  }

  func update() {
    for (item, key) in zip(items, choices) {
      item.keyEquivalent = ""
      item.toolTip = nil
      guard let key else { continue }
      if active[key] == nil { item.toolTip = L("快捷键冲突，请从菜单打开"); continue }
      item.keyEquivalent = key.title.suffix(1).lowercased()
      item.keyEquivalentModifierMask = key.mask
    }
  }
}
