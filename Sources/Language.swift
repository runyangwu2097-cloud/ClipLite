import AppKit

enum Language: String, CaseIterable {
  case system, chinese = "zh-Hans", english = "en"

  static func resolve(_ choice: Language, preferred: [String]) -> Language {
    guard choice == .system else { return choice }
    let first = preferred.first?.lowercased() ?? ""
    return first == "zh" || first.hasPrefix("zh-") ? .chinese : .english
  }

  static private(set) var choice = isolated ? .system :
    Language(rawValue: UserDefaults.standard.string(forKey: "interfaceLanguage") ?? "") ?? .system
  static private(set) var current = resolve(choice, preferred: Locale.preferredLanguages)
  static var locale: Locale { Locale(identifier: current == .chinese ? "zh_CN" : "en_US") }

  static func select(_ value: Language) {
    choice = value
    if !isolated { UserDefaults.standard.set(value.rawValue, forKey: "interfaceLanguage") }
    current = resolve(value, preferred: Locale.preferredLanguages)
    app.refreshLanguage()
  }

  var resources: Bundle {
    #if TEST
      let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        .appendingPathComponent("Resources")
    #else
      let root = Bundle.main.resourceURL!
    #endif
    return Bundle(url: root.appendingPathComponent(rawValue + ".lproj"))!
  }
  static let chineseBundle = Language.chinese.resources
  static let englishBundle = Language.english.resources
}

func L(_ key: String, _ values: CVarArg...) -> String {
  let bundle = Language.current == .chinese ? Language.chineseBundle : Language.englishBundle
  let text = bundle.localizedString(forKey: key, value: key, table: nil)
  return values.isEmpty ? text : String(format: text, locale: Language.locale, arguments: values)
}

extension App {
  @objc func localeChanged() {
    DispatchQueue.main.async {
      if Language.choice == .system,
         Language.resolve(.system, preferred: Locale.preferredLanguages) != Language.current {
        Language.select(.system)
      }
    }
  }

  func refreshLanguage() {
    // Preserve the registered hotkeys, pause state and any unsaved settings.
    for item in status.menu?.items ?? [] {
      guard let key = item.representedObject as? String else { continue }
      item.title = L(key == "暂停采集" && clip.paused ? "恢复采集" : key)
      if item.toolTip != nil { item.toolTip = L("快捷键冲突，请从菜单打开") }
    }
    status.button?.title = ""
    status.length = NSStatusItem.squareLength
    dropWindow()
    settings.updateLabels()
    if guide.isVisible { guide.render() }
    shot?.refreshCaptureLanguage()
  }
}
