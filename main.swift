import Cocoa
import WebKit

final class NoteWindow: NSWindow {
  weak var preview: PaperPreview?
  var inlineEditing = false
  var closeEdit: (() -> Void)?
  var resizeUI: (() -> Void)?

  weak var toolbarGlass: NSView?
  weak var shareButton: NSButton?
  var paperFrame = NSRect.zero
  func shouldMove(at point: NSPoint) -> Bool {
    guard let content = contentView, !styleMask.contains(.fullScreen) else { return false }
    let local = content.convert(point, from: nil)
    let p = NSPoint(x: local.x, y: content.bounds.height - local.y)
    guard content.bounds.insetBy(dx: 5, dy: 5).contains(local) else { return false }

    if p.y < 48 && p.x < 86 { return false }
    if let bar = toolbarGlass, bar.frame.contains(local) { return false }
    if p.x > content.bounds.width - 7 { return false }
    if p.y < 32 { return true }
    return paperFrame.isEmpty || !paperFrame.insetBy(dx: -12, dy: 0).contains(p)
  }
  weak var formatMenu: NSMenu?

  // Some keyboard layouts send the shifted character instead of a digit.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
    if (flags == .command && event.charactersIgnoringModifiers == "=") ||
       (flags == [.command, .shift] && event.charactersIgnoringModifiers == "+") {
      preview?.larger()
      return true
    }
    if inlineEditing, flags == [.command, .shift], let menu = formatMenu,
      let digit = ["&": "7", "*": "8", "(": "9"][event.charactersIgnoringModifiers ?? ""],
      let item = menu.items.first(where: {
        $0.keyEquivalent == digit && $0.keyEquivalentModifierMask == flags
      })
    {
      menu.performActionForItem(at: menu.index(of: item))
      return true
    }
    return super.performKeyEquivalent(with: event)
  }

  override func sendEvent(_ event: NSEvent) {
    if preview?.handle(event) == true { return }
    if !inlineEditing, event.type == .keyDown, event.keyCode == 36 || event.keyCode == 76,
      event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
      attachedSheet == nil, NSApp.modalWindow == nil, !(firstResponder is NSTextView),
      let button = shareButton, button.isEnabled
    {
      if !event.isARepeat { button.performClick(nil) }
      return
    }
    if event.type == .leftMouseDown, event.clickCount == 1, shouldMove(at: event.locationInWindow) {
      if inlineEditing {
        while let next = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
          if next.type == .leftMouseUp {
            closeEdit?()
            return
          }
          let p = next.locationInWindow
          let q = event.locationInWindow
          if hypot(p.x - q.x, p.y - q.y) > 2 { break }
        }
      }
      performDrag(with: event)
      return
    }
    super.sendEvent(event)
  }
}
// The label keeps its native menu behavior. Forward presses in the surrounding
// glass to the same pop-up, including the padding above and below the label.
final class FontSizeGlass: NSGlassEffectView {
  weak var popup: NSPopUpButton?

  override func hitTest(_ point: NSPoint) -> NSView? {
    guard !isHidden, alphaValue > 0, let popup, popup.isEnabled else { return nil }
    let local = convert(point, from: superview)
    let radius = bounds.height / 2
    guard NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).contains(local) else {
      return nil
    }
    if let hit = super.hitTest(point), hit === popup || hit.isDescendant(of: popup) { return hit }
    return self
  }

  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  override func mouseDown(with event: NSEvent) { popup?.performClick(self) }
}

// Keep the SVGs as template artwork so AppKit handles appearance and selection.
private enum ThemeLabels {
  static let names = ["ChatGPT", "Claude"]

  static func make(compact: Bool, iconsOnly: Bool) -> [NSImage]? {
    func svg(_ name: String) -> NSImage? {
      guard let url = Bundle.main.url(forResource: name, withExtension: "svg") else { return nil }
      return NSImage(contentsOf: url)
    }
    guard let gpt = svg("openai"), let claude = svg("claude"), let wordmark = svg("claude-text")
    else { return nil }
    let side: CGFloat = iconsOnly ? 17 : (compact ? 15 : 17)
    let gap: CGFloat = compact ? 4 : 5
    let font = NSFont.systemFont(ofSize: compact ? 12 : 13, weight: .semibold)
    let title = NSAttributedString(
      string: names[0], attributes: [.font: font, .foregroundColor: NSColor.black])
    let wordHeight: CGFloat = compact ? 11.5 : 12.5
    let wordWidth = wordHeight * 97 / 24
    return [gpt, claude].enumerated().map { index, symbol in
      let textWidth = index == 0 ? title.size().width : wordWidth
      let size = NSSize(width: iconsOnly ? side : ceil(side + gap + textWidth), height: side)
      let image = NSImage(size: size, flipped: false) { _ in
        symbol.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        if !iconsOnly {
          let x = side + gap
          if index == 0 {
            title.draw(at: NSPoint(x: x, y: ceil((side - title.size().height) / 2)))
          } else {
            wordmark.draw(
              in: NSRect(
                x: x, y: (side - wordHeight) / 2 - 0.5, width: wordWidth, height: wordHeight))
          }
        }
        return true
      }
      image.isTemplate = true
      image.accessibilityDescription = names[index]
      return image
    }
  }
}

// AppKit paints a track even with no selection. Reuse that exact material
// behind the two single actions without changing their events or accessibility.
private final class ActionTrack: NSSegmentedControl {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }

  static func install(in panel: NSView) -> ActionTrack {
    let track = ActionTrack(labels: [" "], trackingMode: .momentary, target: nil, action: nil)
    track.borderShape = .capsule
    track.segmentDistribution = .fillEqually
    if #available(macOS 27, *) { track.role = .tabs }
    track.setAccessibilityElement(false)
    track.setAccessibilityChildren([])
    track.refusesFirstResponder = true
    track.frame = panel.bounds
    track.autoresizingMask = [.width, .height]
    panel.addSubview(track, positioned: .below, relativeTo: nil)
    return track
  }
}

final class NoticeGlass: NSGlassEffectView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
class App: NSObject, NSMenuItemValidation, NSApplicationDelegate, WKNavigationDelegate,
  WKScriptMessageHandler,
  NSSharingServiceDelegate, NSWindowDelegate
{
  func applicationWillTerminate(_ notification: Notification) { if editPending { history.save() } }
  func windowDidResize(_ notification: Notification) {
    win.resizeUI?()
    placeGrips()
  }
  var editing = false
  var edited = false
  var editPending = false
  var editCount = 0

  func roundControl(_ button: NSButton) -> NSGlassEffectView {
    button.title = ""
    button.imagePosition = .imageOnly
    button.isBordered = false
    button.controlSize = .extraLarge
    button.imageScaling = .scaleNone
    button.contentTintColor = .labelColor
    let glass = NSGlassEffectView()
    glass.cornerRadius = 18
    glass.contentView = button
    if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
    return glass
  }
  @objc func toggleEditing() {
    guard loaded else { return }
    win.makeFirstResponder(web)
    if editing {
      web.evaluateJavaScript("finishBlock()")
      return
    }
    web.evaluateJavaScript(
      "beginInline(\(width),\([15,17,20][size.indexOfSelectedItem]),\(background.selectedSegment),\(theme.selectedSegment))"
    )
  }
  private func addFormatMenu(to bar: NSMenu) {
    let menu = NSMenu(title: "格式")
    win.formatMenu = menu
    func add(
      _ title: String, _ command: String, _ key: String,
      _ modifiers: NSEvent.ModifierFlags = .command
    ) {
      let item = menu.addItem(
        withTitle: title, action: #selector(formatText(_:)),
        keyEquivalent: modifiers.contains(.shift) ? key.uppercased() : key)
      item.target = self
      item.keyEquivalentModifierMask = modifiers
      item.representedObject = command
    }
    add("加粗", "bold", "b")
    add("斜体", "italic", "i")
    add("下划线", "underline", "u")
    add("删除线", "strike", "x", [.command, .shift])
    add("行内代码", "code", "c", [.command, .control])
    add("插入链接", "link", "k")
    menu.addItem(.separator())
    add("正文", "0", "0", [.command, .option])
    for level in 1...6 { add("\(level) 级标题", String(level), String(level)) }
    menu.addItem(.separator())
    add("有序列表", "ordered", "7", [.command, .shift])
    add("无序列表", "bullet", "8", [.command, .shift])
    add("引用", "quote", "9", [.command, .shift])
    bar.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
  }

  lazy var exports = NoteExports(owner: self)
  lazy var preview = PaperPreview(self, testing: false)
  lazy var history = NoteHistory(self, testing: false)
  var canUndoNote = false
  var canRedoNote = false

  func beginDocument() {
    canUndoNote = false
    canRedoNote = false
    preview.reset()
    web.evaluateJavaScript("resetReadingPosition(); resetEditHistory()")
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(undoText) { return canUndoNote }
    if item.action == #selector(redoText) { return canRedoNote }
    return item.action != #selector(formatText(_:)) || editing
  }

  @objc func undoText() { web.evaluateJavaScript("stepEditHistory(false)") }
  @objc func redoText() { web.evaluateJavaScript("stepEditHistory(true)") }

  @objc func formatText(_ item: NSMenuItem) {
    guard editing, let command = item.representedObject as? String else { return }
    win.makeFirstResponder(web)
    web.callAsyncJavaScript(
      "return formatMarkdown(command)", arguments: ["command": command],
      in: nil, in: .page, completionHandler: nil)
  }

  func handleEdit(_ kind: String, _ text: String) {
    if kind == "undoState" {
      canUndoNote = text.first == "1"
      canRedoNote = text.last == "1"
      return
    }
    editing = kind != "done"
    win.inlineEditing = editing
    if kind == "change" {
      version += 1
      png = nil
      hideNotice()
      source = text
      markdown = text
      rich = ""
      edited = true
      let ticket = version
      editCount = board.changeCount
      editPending = true
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.32) { [weak self] in
        guard let self, self.version == ticket else { return }
        self.render()
      }
    } else if !editing {
      seen = board.changeCount
      if editPending || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { render() }
    }
  }
  @objc func selectCopy(_ sender: Any?) {
    if editing {
      NSApp.sendAction(NSSelectorFromString("copy:"), to: nil, from: sender)
    } else {
      copyPNG()
    }
  }
  @objc func selectDocumentText() {
    guard loaded else { return }
    win.makeFirstResponder(web)
    web.evaluateJavaScript("selectDocument()")
  }
  @objc func selectPaste(_ sender: Any?) {
    if editing {
      NSApp.sendAction(NSSelectorFromString("paste:"), to: nil, from: sender)
    } else {
      pasteText()
    }
  }

  let theme = NSSegmentedControl(
    labels: ["ChatGPT", "Claude"], trackingMode: .selectOne, target: nil, action: nil)
  let air = NSButton()
  var service: NSSharingService?
  var sharedURL: URL?
  func prepareShare(_ bytes: Data) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let url = folder.appendingPathComponent("NoteShot.png")
    sharedURL = url
    try bytes.write(to: url, options: .atomic)
    return url
  }
  func finishShare(_ message: String) {
    if let url = sharedURL {
      try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }
    sharedURL = nil
    service = nil
    air.isEnabled = png != nil
    inform(message)
  }
  @objc func airDrop() {
    guard let bytes = png, service == nil else { return }
    do {
      let url = try prepareShare(bytes)
      guard let share = NSSharingService(named: .sendViaAirDrop), share.canPerform(withItems: [url])
      else {
        finishShare("隔空投送不可用")
        return
      }
      service = share
      share.delegate = self
      air.isEnabled = false
      inform("选择接收设备")
      share.perform(withItems: [url])
    } catch { finishShare("准备图片失败") }
  }
  func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
    finishShare("已分享图片")
  }
  func sharingService(
    _ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error
  ) {
    finishShare((error as NSError).code == NSUserCancelledError ? "已取消" : "投送未完成")
  }

  let web = WKWebView(frame: .zero)
  let win = NoteWindow(
    contentRect: NSRect(x: 0, y: 0, width: 810, height: 680),
    styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
    backing: .buffered, defer: false)
  let status = NSTextField(labelWithString: "")
  let notice = NoticeGlass()
  let mark = NSImageView()
  var dismissal: DispatchWorkItem?
  func hideNotice() {
    dismissal?.cancel()
    notice.alphaValue = 0
  }
  func inform(_ message: String) {
    dismissal?.cancel()
    let success = message.hasPrefix("已复制") || message == "已分享图片"
    mark.image = NSImage(
      systemSymbolName: success ? "checkmark.circle.fill" : "info.circle",
      accessibilityDescription: nil)
    mark.contentTintColor = success ? .systemGreen : .secondaryLabelColor
    status.stringValue = message
    noticeWidth?.constant = min(win.frame.width - 18, ceil(status.intrinsicContentSize.width) + 52)
    win.contentView?.layoutSubtreeIfNeeded()
    notice.alphaValue = 1
    let task = DispatchWorkItem { [weak self] in
      guard let self else { return }
      NSAnimationContext.runAnimationGroup { context in
        context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
        self.notice.animator().alphaValue = 0
      }
    }
    dismissal = task
    DispatchQueue.main.asyncAfter(deadline: .now() + (success ? 1.25 : 2.6), execute: task)
  }
  var noticeWidth: NSLayoutConstraint?

  let grips = [NoticeGlass(), NoticeGlass()]
  func placeGrips(animate: Bool = false) {
    // The reported paper rect has a top-left origin. Convert to AppKit only at the end.
    let rect = win.paperFrame
    let h = web.bounds.height
    let top = max(56, rect.minY)
    let bottom = min(h - 60, rect.maxY)
    let span = bottom - top
    let length = min(42, max(16, (span * 0.38).rounded()), max(12, span - 6))
    let center = h - (top + bottom) / 2
    for (idx, grip) in grips.enumerated() {
      grip.isHidden = rect.isEmpty || span < 14
      guard !grip.isHidden else { continue }
      let x = idx == 0 ? rect.minX : rect.maxX
      let diameter: CGFloat = preview.resizing ? 16 : 12
      let gripLength = preview.resizing ? min(length + 8, span - 2) : length
      grip.cornerRadius = diameter / 2
      let frame = NSRect(x: x - diameter / 2, y: center - gripLength / 2, width: diameter, height: gripLength)
      if animate { grip.animator().frame = frame } else { grip.frame = frame }
    }
  }
  var width = 720
  let size = NSPopUpButton()
  let background = NSSegmentedControl(
    labels: ["白底", "黑底", "透明"], trackingMode: .selectOne, target: nil, action: nil)
  let stops = [540, 720, 960]
  func userContentController(
    _ controller: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    if message.name == "inlineEdit", let values = message.body as? [String], values.count == 2 {
      handleEdit(values[0], values[1])
      return
    }
    guard let args = message.body as? [NSNumber] else { return }
    if message.name == "paperFrame", args.count == 4 {
      win.paperFrame = NSRect(
        x: web.frame.minX + args[0].doubleValue, y: args[1].doubleValue, width: args[2].doubleValue,
        height: args[3].doubleValue)
      placeGrips()
      return
    }
    guard message.name == "edge", args.count == 3 else { return }
    width = max(320, min(1440, args[0].intValue))
    preview.edge(width, final: args[1].boolValue, snapped: args[2].boolValue)
    adjust(args[1].boolValue)
  }
  var source = "", version = 0, loaded = false
  var rich = "", markdown = ""
  func loadText(_ text: String) {
    history.beginImport()
    beginDocument()
    edited = false
    editPending = false
    source = text
    markdown = text
    let html = board.string(forType: .html) ?? ""
    rich = html.range(of: "<table", options: .caseInsensitive) != nil ? html : ""
    render()
  }
  var png: Data? { didSet { air.isEnabled = png != nil && service == nil } }
  var seen = -1
  func applicationDidBecomeActive(_ n: Notification) {
    if !win.isVisible && !win.isMiniaturized && loaded { win.makeKeyAndOrderFront(nil) }
    if loaded { autoPaste() }
  }
  func autoPaste() {
    guard !editing else { return }
    let count = board.changeCount
    guard count != seen else { return }
    seen = count
    let ignore: [NSPasteboard.PasteboardType] = [
      .png, .tiff, .fileURL, .init("org.nspasteboard.ConcealedType"),
      .init("org.nspasteboard.TransientType"),
    ]
    guard board.availableType(from: ignore) == nil, let s = board.string(forType: .string),
      !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, board.changeCount == count
    else { return }
    loadText(s)
  }
  let board = NSPasteboard.general
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    if win.isMiniaturized { win.deminiaturize(nil) }
    win.makeKeyAndOrderFront(nil)
    if loaded { autoPaste() }
    return false
  }
  private var iconObservation: NSKeyValueObservation?

  private func followSystemIcon() {
    iconObservation = NSApp.observe(\.effectiveAppearance, options: [.initial, .new]) { app, _ in
      let dark = app.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
      let name = dark ? "NoteShot-dark" : "NoteShot"
      guard let url = Bundle.main.url(forResource: name, withExtension: "icns"),
        let icon = NSImage(contentsOf: url)
      else { return }
      app.applicationIconImage = icon
    }
  }

  @objc func showAbout(_ sender: Any?) {
    let style = NSMutableParagraphStyle()
    style.alignment = .center
    let profile = NSAttributedString(string: "GitHub · @JackyguoSH", attributes: [
      .link: URL(string: "https://github.com/JackyguoSH")!,
      .font: NSFont.systemFont(ofSize: 13),
      .foregroundColor: NSColor.linkColor,
      .paragraphStyle: style
    ])
    NSApp.orderFrontStandardAboutPanel(options: [.credits: profile])
  }

  func applicationDidFinishLaunching(_ n: Notification) {
    let bar = NSMenu()
    func menu(_ title: String, _ items: [(String, Selector, String)], target: AnyObject) {
      let m = NSMenu(title: title)
      for (label, action, key) in items {
        let i = m.addItem(withTitle: label, action: action, keyEquivalent: key)
        i.target = target
        i.keyEquivalentModifierMask = .command
      }
      let item = NSMenuItem()
      bar.addItem(item)
      item.submenu = m
    }
    win.isReleasedWhenClosed = false
    menu(
      "NoteShot",
      [
        ("隐藏 NoteShot", #selector(NSApplication.hide(_:)), "h"),
        ("退出 NoteShot", #selector(NSApplication.terminate(_:)), "q"),
      ], target: NSApp)
    if let appMenu = bar.items.first?.submenu {
      appMenu.insertItem(.separator(), at: 0)
      appMenu.insertItem(withTitle: "关于 NoteShot", action: #selector(showAbout(_:)),
                         keyEquivalent: "", at: 0).target = self
    }
    menu("文件", [("关闭窗口", #selector(NSWindow.performClose(_:)), "w")], target: win)
    menu(
      "编辑",
      [
        ("编辑 / 完成", #selector(toggleEditing), "e"), ("粘贴", #selector(selectPaste(_:)), "v"),
        ("复制", #selector(selectCopy(_:)), "c"), ("复制图片", #selector(copyPNG), ""),
        ("复制 Markdown", #selector(copyText), ""),
      ], target: self)
    if let m = bar.items.last?.submenu {
      m.addItem(withTitle: "撤销", action: #selector(undoText), keyEquivalent: "z").target = self
      let redo = m.addItem(withTitle: "重做", action: #selector(redoText), keyEquivalent: "Z")
      redo.target = self
      redo.keyEquivalentModifierMask = [.command, .shift]
      m.addItem(.separator())
      m.addItem(withTitle: "剪切", action: NSSelectorFromString("cut:"), keyEquivalent: "x")
      m.addItem(withTitle: "全选", action: #selector(selectDocumentText), keyEquivalent: "a").target = self
    }

    addFormatMenu(to: bar)
    if let fileMenu = bar.items[1].submenu { exports.install(in: fileMenu) }
    preview.install(on: bar)
    history.install(on: bar)
    NSApp.mainMenu = bar
    win.title = "NoteShot"
    win.titleVisibility = .hidden
    win.titlebarAppearsTransparent = true
    win.isMovable = true
    win.isMovableByWindowBackground = false
    followSystemIcon()
    win.minSize = NSSize(width: 320, height: 300)
    win.delegate = self
    win.closeEdit = { [weak self] in self?.web.evaluateJavaScript("finishBlock()") }
    win.center()
    let view = win.contentView!
    let prefs = UserDefaults.standard
    let old = prefs.object(forKey: "option0") as? Int ?? 1
    width = prefs.object(forKey: "paperWidth") as? Int ?? stops[old]
    size.addItems(withTitles: ["小字 15", "正文 17", "大字 20"])
    size.selectItem(at: prefs.object(forKey: "option1") as? Int ?? 1)
    size.target = self
    size.action = #selector(change)
    func group(_ views: [NSView], spacing: CGFloat) -> NSStackView {
      let group = NSStackView(views: views)
      group.orientation = .horizontal
      group.alignment = .centerY
      group.spacing = spacing
      group.detachesHiddenViews = false
      group.translatesAutoresizingMaskIntoConstraints = false
      return group
    }
    for control in [theme, background] {
      control.segmentDistribution = .fillEqually
      control.borderShape = .capsule
      if #available(macOS 27, *) {
        control.role = .tabs
      }
      control.target = self
      control.action = #selector(change)
    }
    theme.setAccessibilityLabel("排版主题")
    let fullLabels = ThemeLabels.make(compact: false, iconsOnly: false)
    let smallLabels = ThemeLabels.make(compact: true, iconsOnly: false)
    let icons = ThemeLabels.make(compact: true, iconsOnly: true)
    for (i, name) in ThemeLabels.names.enumerated() {
      theme.setToolTip(name, forSegment: i)
      theme.setImageScaling(.scaleNone, forSegment: i)
    }
    background.setAccessibilityLabel("图片背景")
    background.setToolTip("白底", forSegment: 0)
    background.setToolTip("黑底", forSegment: 1)
    background.setToolTip("透明背景使用深色文字", forSegment: 2)
    let savedBackground = prefs.integer(forKey: "imageBackground")
    background.selectedSegment =
      (0..<background.segmentCount).contains(savedBackground) ? savedBackground : 0
    let requestedTheme = prefs.integer(forKey: "noteTheme")
    let selectedTheme = requestedTheme == 1 ? 1 : 0
    theme.selectedSegment = selectedTheme
    if selectedTheme != requestedTheme { prefs.set(selectedTheme, forKey: "noteTheme") }
    let glyph = NSImage(size: NSSize(width: 20, height: 20), flipped: false) { _ in
      NSColor.black.set()
      let center = NSPoint(x: 10, y: 9.6)
      NSBezierPath(ovalIn: NSRect(x: 8.7, y: 8.3, width: 2.6, height: 2.6)).fill()
      for radius: CGFloat in [3.7, 6.1, 8.5] {
        let path = NSBezierPath()
        path.appendArc(
          withCenter: center, radius: radius, startAngle: -60, endAngle: 240, clockwise: false)
        path.lineWidth = 1.15
        path.lineCapStyle = .round
        path.stroke()
      }
      return true
    }
    glyph.isTemplate = true
    air.image = glyph
    let airGlass = roundControl(air)
    air.setAccessibilityLabel("隔空投送")
    air.toolTip = "隔空投送 PNG 图片  ↩"
    win.shareButton = air
    air.target = self
    air.action = #selector(airDrop)
    air.isEnabled = false
    let typeGlass = FontSizeGlass()
    typeGlass.popup = size
    typeGlass.cornerRadius = 18
    let airPanel = NSView()
    airGlass.contentView = airPanel
    air.translatesAutoresizingMaskIntoConstraints = false
    airPanel.addSubview(air)
    NSLayoutConstraint.activate([
      air.leadingAnchor.constraint(equalTo: airPanel.leadingAnchor),
      air.trailingAnchor.constraint(equalTo: airPanel.trailingAnchor),
      air.topAnchor.constraint(equalTo: airPanel.topAnchor),
      air.bottomAnchor.constraint(equalTo: airPanel.bottomAnchor),
    ])
    let sizePanel = NSView()
    let actionTracks = [ActionTrack.install(in: sizePanel), ActionTrack.install(in: airPanel)]
    typeGlass.contentView = sizePanel
    size.translatesAutoresizingMaskIntoConstraints = false
    sizePanel.addSubview(size)
    NSLayoutConstraint.activate([
      size.centerXAnchor.constraint(equalTo: sizePanel.centerXAnchor),
      size.centerYAnchor.constraint(equalTo: sizePanel.centerYAnchor),
    ])
    if #available(macOS 27, *) { typeGlass.effectIsInteractive = true }
    let typeWidth = typeGlass.widthAnchor.constraint(equalToConstant: 82)
    // A glass container composites its glass views above ordinary siblings.
    // Put each segmented control inside the corresponding glass content view.
    func tabGlass(_ control: NSSegmentedControl) -> NSGlassEffectView {
      let track = NSGlassEffectView()
      track.cornerRadius = 18
      track.clipsToBounds = false
      control.clipsToBounds = false
      track.contentView = control
      return track
    }
    let themeGlass = tabGlass(theme)
    let backgroundGlass = tabGlass(background)
    let controlHeight = themeGlass.heightAnchor.constraint(equalToConstant: 36)
    let tabWidthDifference = themeGlass.widthAnchor.constraint(
      equalTo: backgroundGlass.widthAnchor, constant: 14)
    let controls = group([themeGlass, backgroundGlass, typeGlass, airGlass], spacing: 8)
    controls.distribution = .fill
    controls.clipsToBounds = false
    size.setAccessibilityLabel("正文字号")
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    size.isBordered = false
    size.toolTip = "正文字号"
    size.font = .systemFont(ofSize: 13, weight: .medium)
    let glass = NSGlassEffectContainerView()
    win.toolbarGlass = glass
    glass.spacing = 0
    glass.clipsToBounds = false
    let panel = NSView()
    panel.clipsToBounds = false
    glass.contentView = panel
    panel.addSubview(controls)
    win.isOpaque = false
    win.backgroundColor = .clear
    let backdrop = NSVisualEffectView()
    backdrop.material = .hudWindow
    backdrop.blendingMode = .behindWindow
    // Keep the native blur when focus moves back to the source app.
    backdrop.state = .active
    web.underPageBackgroundColor = .clear
    // WebKit paints its own canvas behind transparent HTML on macOS.
    if web.responds(to: NSSelectorFromString("_setDrawsBackground:")) {
      web.setValue(false, forKey: "drawsBackground")
    }
    for v in [backdrop, web, glass] {
      v.translatesAutoresizingMaskIntoConstraints = false
      view.addSubview(v)
    }
    for g in grips {
      g.cornerRadius = 6
      g.isHidden = true
      let line = NSView(frame: NSRect(x: 0, y: 0, width: 2, height: 18))
      line.wantsLayer = true
      line.layer?.cornerRadius = 1
      line.layer?.backgroundColor = NSColor.gray.withAlphaComponent(0.72).cgColor
      let base = NSView()
      line.translatesAutoresizingMaskIntoConstraints = false
      base.addSubview(line)
      NSLayoutConstraint.activate([
        line.centerXAnchor.constraint(equalTo: base.centerXAnchor),
        line.centerYAnchor.constraint(equalTo: base.centerYAnchor),
        line.widthAnchor.constraint(equalToConstant: 2),
        line.heightAnchor.constraint(equalTo: base.heightAnchor, multiplier: 0.43),
      ])
      g.contentView = base
      view.addSubview(g, positioned: .below, relativeTo: glass)
    }
    // Keep the system inset for the window controls without any toolbar actions.
    win.toolbarStyle = .unified
    win.toolbar = NSToolbar(identifier: "NoteActions")
    win.titlebarSeparatorStyle = .none
    let barWidth = glass.widthAnchor.constraint(equalToConstant: 498)
    let bottom = glass.bottomAnchor.constraint(equalTo: view.bottomAnchor)
    let barHeight = glass.heightAnchor.constraint(equalToConstant: 48)
    win.resizeUI = { [weak self, weak view] in
      guard let self, let view else { return }
      let w = view.bounds.width
      let compact = w < 480
      let narrow = w < 430
      let iconsOnly = w < 390
      barWidth.constant = min(498, w - (narrow ? 16 : 20))
      // Leave six points around the expanding tab indicator inside the container.
      let inset = min(18, (w - barWidth.constant) / 2)
      bottom.constant = 6 - inset
      if let labels = iconsOnly ? icons : (compact ? smallLabels : fullLabels) {
        for (index, image) in labels.enumerated()
        where self.theme.image(forSegment: index) !== image {
          self.theme.setLabel("", forSegment: index)
          self.theme.setImage(image, forSegment: index)
        }
      }
      // Keep all four glass surfaces on the same native control size.
      let height: CGFloat = narrow ? 28 : 36
      controlHeight.constant = height
      barHeight.constant = height + 12
      for surface in [themeGlass, backgroundGlass, typeGlass, airGlass] {
        surface.cornerRadius = height / 2
      }
      self.air.controlSize = narrow ? .large : .extraLarge
      tabWidthDifference.constant = iconsOnly ? -26 : (narrow ? 46 : (compact ? 52 : 60))
      typeWidth.constant = compact ? (narrow ? 44 : 51) : 82
      controls.spacing = narrow ? 4 : (compact ? 6 : 8)
      for (i, title) in ["小字 15", "正文 17", "大字 20"].enumerated() {
        let label = compact ? String(title.suffix(2)) : title
        if self.size.item(at: i)?.title != label { self.size.item(at: i)?.title = label }
      }
      self.size.font = .systemFont(ofSize: compact ? 12 : 13, weight: .medium)
      for control in [self.theme, self.background] + actionTracks {
        control.controlSize = narrow ? .large : .extraLarge
        control.font = .systemFont(
          ofSize: w < 360 ? 10.5 : (narrow ? 11.5 : (compact ? 12 : 13)), weight: .medium)
      }
    }
    win.resizeUI?()
    NSLayoutConstraint.activate([
      backdrop.topAnchor.constraint(equalTo: view.topAnchor),
      backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      backdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      web.topAnchor.constraint(equalTo: view.topAnchor),
      web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      bottom,
      glass.centerXAnchor.constraint(equalTo: web.centerXAnchor), barWidth, barHeight,
      controls.centerYAnchor.constraint(equalTo: panel.centerYAnchor),
      controls.leadingAnchor.constraint(equalTo: panel.leadingAnchor),
      controls.trailingAnchor.constraint(equalTo: panel.trailingAnchor),
      typeWidth, tabWidthDifference, controlHeight,
      backgroundGlass.heightAnchor.constraint(equalTo: themeGlass.heightAnchor),
      typeGlass.heightAnchor.constraint(equalTo: themeGlass.heightAnchor),
      airGlass.heightAnchor.constraint(equalTo: themeGlass.heightAnchor),
      airGlass.widthAnchor.constraint(equalTo: airGlass.heightAnchor),
    ])
    let noticePanel = NSView()
    notice.contentView = noticePanel
    notice.cornerRadius = 17
    notice.alphaValue = 0
    notice.translatesAutoresizingMaskIntoConstraints = false
    view.addSubview(notice)
    status.lineBreakMode = .byTruncatingTail
    status.font = .systemFont(ofSize: 13, weight: .medium)
    let content = group([mark, status], spacing: 6)
    noticePanel.addSubview(content)
    noticeWidth = notice.widthAnchor.constraint(equalToConstant: 130)
    NSLayoutConstraint.activate([
      noticeWidth!, notice.heightAnchor.constraint(equalToConstant: 34),
      notice.centerXAnchor.constraint(equalTo: glass.centerXAnchor),
      notice.bottomAnchor.constraint(equalTo: glass.topAnchor, constant: -10),
      content.centerXAnchor.constraint(equalTo: noticePanel.centerXAnchor),
      content.centerYAnchor.constraint(equalTo: noticePanel.centerYAnchor),
      mark.widthAnchor.constraint(equalToConstant: 16),
      mark.heightAnchor.constraint(equalToConstant: 16),
    ])
    web.configuration.userContentController.add(self, name: "paperFrame")
    web.configuration.userContentController.add(self, name: "edge")
    web.configuration.userContentController.add(self, name: "inlineEdit")
    web.navigationDelegate = self
    let url = Bundle.main.url(forResource: "index", withExtension: "html")!
    web.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    win.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }
  func webView(
    _ w: WKWebView, decidePolicyFor a: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) { decisionHandler(a.request.url?.isFileURL == true ? .allow : .cancel) }
  func webView(_ w: WKWebView, didFinish nav: WKNavigation!) {
    preview.applyGrid()
    loaded = true
    if !source.isEmpty && seen == board.changeCount {
      render()
    } else if NSApp.isActive {
      autoPaste()
    }
  }

  @objc func pasteText() {
    guard let s = board.string(forType: .string),
      !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    else {
      inform("请先复制 Markdown 文本")
      return
    }
    seen = board.changeCount
    loadText(s)
  }
  func adjust(_ final: Bool) {
    if final {
      UserDefaults.standard.set(width, forKey: "paperWidth")
      if !source.isEmpty { render() }
    } else if loaded && !source.isEmpty {
      version += 1
      png = nil
      hideNotice()

    }
  }
  @objc func change() {
    UserDefaults.standard.set(theme.selectedSegment, forKey: "noteTheme")
    UserDefaults.standard.set(background.selectedSegment, forKey: "imageBackground")
    UserDefaults.standard.set(size.indexOfSelectedItem, forKey: "option1")
    if editing || !source.isEmpty { render() }
  }
  @objc func copyText() {
    if !source.isEmpty {
      board.clearContents()
      board.setString(markdown, forType: .string)
      seen = board.changeCount
      inform("已复制 Markdown")
    }
  }
  @objc func copyPNG() {
    guard let data = png else { return }
    board.clearContents()
    inform(board.setData(data, forType: .png) ? "已复制图片" : "复制失败，请重试")
    seen = board.changeCount
  }
  func render() {
    version += 1
    let ticket = version
    let count = editPending ? editCount : board.changeCount
    editPending = false
    png = nil
    hideNotice()
    guard loaded else { return }
    if source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
      if editing {
        web.evaluateJavaScript("stylePreview(\(width),\([15,17,20][size.indexOfSelectedItem]),\(background.selectedSegment),\(theme.selectedSegment))")
        return
      }
      win.paperFrame = .zero
      placeGrips()
      web.evaluateJavaScript(
        "resetPreview()"
      )
      return
    }
    let mode = background.selectedSegment
    let args: [String: Any] = [
      "edited": edited, "theme": theme.selectedSegment, "html": rich, "mode": mode,
      "src": source, "width": width, "size": [15, 17, 20][size.indexOfSelectedItem],
    ]
    Task { @MainActor in
      do {
        let result: Any = try await withCheckedThrowingContinuation { cont in
          web.callAsyncJavaScript(
            "const text=edited ? src : normalizeNoteSource(restoreTables(src,html));return [text,await layout(text,width,size,mode,theme,edited)]",
            arguments: args, in: nil, in: .page
          ) { cont.resume(with: $0) }
        }
        guard ticket == version, let pair = result as? [Any], let values = pair.last as? [NSNumber]
        else { return }
        markdown = pair[0] as? String ?? source
        history.save()
        let r = values.map { CGFloat($0.doubleValue) }
        let config = WKPDFConfiguration()
        config.allowTransparentBackground = mode == 2
        config.rect = CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
        let pdf = try await web.pdf(configuration: config)
        guard ticket == version else { return }
        let data = await Task.detached { encode(pdf, mode) }.value
        guard ticket == version else { return }
        guard let data = data else {
          inform("图片过长，请用文件菜单分段保存")
          return
        }
        png = data
        if board.changeCount == count { copyPNG() } else { inform("已保留新剪贴板，可在编辑菜单复制图片") }
      } catch {
        guard ticket == version else { return }
        inform("生成失败，请重新粘贴")
      }
    }
  }
}
func encode(_ data: Data, _ mode: Int) -> Data? {
  guard let provider = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(provider),
    let page = doc.page(at: 1)
  else { return nil }
  let b = page.getBoxRect(.mediaBox)
  let scale = min(2.5, 32000 / b.height)
  guard scale >= 0.85 else { return nil }
  let w = Int(ceil(b.width * scale))
  let h = Int(ceil(b.height * scale))
  guard
    let c = CGContext(
      data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
      space: CGColorSpaceCreateDeviceRGB(),
      bitmapInfo: (mode == 2 ? CGImageAlphaInfo.premultipliedLast : .noneSkipLast).rawValue)
  else { return nil }
  let canvas = CGRect(x: 0, y: 0, width: w, height: h)
  if mode == 2 {
    c.clear(canvas)
  } else {
    c.setFillColor(gray: mode == 1 ? 0 : 1, alpha: 1)
    c.fill(canvas)
  }
  // Keep fractional page edges inside the blank paper margin.
  c.clip(to: canvas.insetBy(dx: 2, dy: 2))
  c.scaleBy(x: scale, y: scale)
  c.drawPDFPage(page)
  guard let image = c.makeImage() else { return nil }
  return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
}
let app = NSApplication.shared
let delegate = App()
app.setActivationPolicy(.regular)
app.delegate = delegate
app.run()
