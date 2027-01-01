import Cocoa
import WebKit

struct NoteRecord: Codable, Equatable {
  var text: String
  var width, size, theme, background: Int
  var title: String {
    let line = text.split(whereSeparator: \.isNewline).first ?? ""
    let label = line.prefix(64).trimmingCharacters(in: CharacterSet(charactersIn: " #*\t>"))
    return label.isEmpty ? "未命名笔记" : String(label.prefix(32)) + (label.count > 32 ? "…" : "")
  }
}

// One slot per imported note. An edit replaces that slot so back/forward stays predictable.
@MainActor final class NoteHistory: NSObject, NSMenuItemValidation {
  private unowned let app: App
  private let file: URL?
  private let prefs: UserDefaults?
  private(set) var records: [NoteRecord] = []
  private(set) var cursor: Int?
  private(set) var enabled: Bool
  private var recordable = true
  private var replaying = false
  private var suspended = false
  private let prefKey = "disableLocalHistory"
  init(_ app: App, testing: Bool, location: URL? = nil) {
    self.app = app
    prefs = testing ? nil : .standard
    enabled = !(prefs?.bool(forKey: prefKey) ?? false)
    if testing {
      file = location
    } else {
      file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
        .appendingPathComponent(Bundle.main.bundleIdentifier ?? "NoteShot", isDirectory: true)
        .appendingPathComponent("History.json")
    }
    super.init()
    if let file, FileManager.default.fileExists(atPath: file.path) {
      do {
        let saved = try JSONDecoder().decode([NoteRecord].self, from: Data(contentsOf: file))
        records = Array(saved.filter { (320...1440).contains($0.width) && (0...2).contains($0.size)
          && (0...1).contains($0.theme) && (0...2).contains($0.background) }.prefix(20))
      } catch { suspended = true }
    }
  }

  private func persist() throws {
    guard let file else { return }
    let fm = FileManager.default
    if records.isEmpty {
      if fm.fileExists(atPath: file.path) { try fm.removeItem(at: file) }
      return
    }
    try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true,
                           attributes: [.posixPermissions: 0o700])
    try JSONEncoder().encode(records).write(to: file, options: .atomic)
    try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
  }

  func beginImport() {
    cursor = nil
    recordable = app.board.availableType(from: [.init("org.nspasteboard.ConcealedType"),
                                                  .init("org.nspasteboard.TransientType")]) == nil
  }

  func save() {
    guard enabled, !suspended, !replaying, recordable,
          !app.markdown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
    let record = NoteRecord(text: app.markdown, width: app.width, size: app.size.indexOfSelectedItem,
                            theme: app.theme.selectedSegment, background: app.background.selectedSegment)
    if let cursor {
      guard records.indices.contains(cursor), records[cursor] != record else { return }
      records[cursor] = record
    } else {
      cursor = 0
      if records.first == record { return }
      records.insert(record, at: 0)
      if records.count > 20 { records.removeLast() }
    }
    do { try persist() } catch { app.inform("无法写入本地历史记录") }
  }

  func install(on bar: NSMenu) {
    let menu = NSMenu(title: "历史记录")
    func add(_ name: String, _ action: Selector, _ key: String = "") {
      menu.addItem(withTitle: name, action: action, keyEquivalent: key).target = self
    }
    add("显示历史记录", #selector(show), "y")
    add("上一条笔记", #selector(older), "[")
    add("下一条笔记", #selector(newer), "]")
    menu.addItem(.separator())
    add("自动保存最近 20 篇笔记", #selector(toggle))
    add("清空历史记录…", #selector(confirmClear))
    bar.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    guard app.loaded, !replaying, app.win.attachedSheet == nil else { return false }
    switch item.action {
    case #selector(toggle): item.state = enabled ? .on : .off
    case #selector(older): return (cursor ?? -1) + 1 < records.count
    case #selector(newer): return (cursor ?? 0) > 0
    case #selector(confirmClear): return !records.isEmpty || suspended
    default: break
    }
    return true
  }

  @objc func toggle() {
    enabled.toggle()
    prefs?.set(!enabled, forKey: prefKey)
    app.inform(enabled ? "已开启本地历史记录" : "已暂停保存，已有记录仍保留")
  }
  @objc private func confirmClear() {
    let alert = NSAlert()
    alert.messageText = "清空本地历史记录？"
    alert.informativeText = "将移除已保存的笔记，当前窗口内容会保留。"
    alert.addButton(withTitle: "清空").hasDestructiveAction = true
    alert.addButton(withTitle: "取消")
    alert.beginSheetModal(for: app.win) { [weak self] response in
      if response == .alertFirstButtonReturn { self?.clear() }
    }
  }
  func clear() {
    let original = records
    records = []
    do {
      try persist()
      cursor = nil
      // A render already in flight must not put the just-cleared note back.
      recordable = false
      suspended = false
      app.inform("历史记录已清空")
    } catch {
      records = original
      app.inform("清空历史记录失败")
    }
  }
  @objc private func show() {
    if suspended { app.inform("历史文件无法读取，已暂停写入"); return }
    if records.isEmpty { app.inform(enabled ? "还没有历史记录" : "历史记录已关闭"); return }
    let menu = NSMenu(title: "最近的笔记")
    for (index, record) in records.enumerated() {
      let item = menu.addItem(withTitle: record.title, action: #selector(pick(_:)), keyEquivalent: "")
      item.tag = index
      item.target = self
      item.state = cursor == index ? .on : .off
      item.toolTip = "\(["ChatGPT","Claude"][record.theme]) · \(["白底","黑底","透明"][record.background]) · \(record.width) · \([15,17,20][record.size]) pt"
    }
    let view = app.win.contentView!
    menu.popUp(positioning: nil, at: NSPoint(x: 24, y: view.bounds.height - 48), in: view)
  }
  @objc private func pick(_ sender: NSMenuItem) { restore(sender.tag) }
  @objc func older() { restore((cursor ?? -1) + 1) }
  @objc func newer() { restore((cursor ?? 0) - 1) }
  func restore(_ index: Int) {
    guard !replaying, records.indices.contains(index), index != cursor, app.loaded else { return }
    let record = records[index]
    replaying = true
    app.web.evaluateJavaScript("if(!composing)finishBlock(false); !composing") { [weak self] value, _ in
      guard let self else { return }
      replaying = false
      guard value as? Bool == true else { app.inform("请先完成文字输入"); return }
      if app.editing || app.editPending { save() }
      if records.indices.contains(index), records[index] == record {
        cursor = index
      } else {
        cursor = records.firstIndex(of: record)
      }
      recordable = true
      app.version += 1
      app.editPending = false
      app.editing = false
      app.win.inlineEditing = false
      app.beginDocument()
      app.seen = app.board.changeCount
      app.source = record.text
      app.markdown = record.text
      app.rich = ""
      app.edited = true
      app.width = record.width
      app.size.selectItem(at: record.size)
      app.theme.selectedSegment = record.theme
      app.background.selectedSegment = record.background
      app.render()
    }
  }
}
