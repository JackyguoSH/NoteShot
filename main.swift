import Cocoa
import WebKit

final class NoteWindow: NSWindow {
  var inlineEditing = false
  var closeEdit: (() -> Void)?
  var resizeUI: (() -> Void)?

  weak var editControl: NSView?
  weak var toolbarGlass: NSView?
  weak var shareButton: NSButton?
  var paperFrame = NSRect.zero
  func shouldMove(at point: NSPoint) -> Bool {
    guard let content = contentView, !styleMask.contains(.fullScreen) else { return false }
    let local = content.convert(point, from: nil)
    let p = NSPoint(x: local.x, y: content.bounds.height - local.y)
    guard content.bounds.insetBy(dx: 5, dy: 5).contains(local) else { return false }
    if let v = editControl, v.convert(v.bounds, to: nil).contains(point) { return false }

    if p.y < 48 && p.x < 86 { return false }
    if let bar = toolbarGlass, bar.frame.contains(local) { return false }
    if p.x > content.bounds.width - 7 { return false }
    if p.y < 32 { return true }
    return paperFrame.isEmpty || !paperFrame.insetBy(dx: -12, dy: 0).contains(p)
  }
  override func sendEvent(_ event: NSEvent) {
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
final class NoticeGlass: NSGlassEffectView {
  override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
class App: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKScriptMessageHandler,
  NSSharingServiceDelegate, NSToolbarDelegate, NSWindowDelegate
{
  func windowDidResize(_ notification: Notification) {
    win.resizeUI?()
    placeGrips()
  }
  let editButton = NSButton()
  let editItem = NSToolbarItem(itemIdentifier: NSToolbarItem.Identifier("editNote"))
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
    for v in [glass, button] {
      v.widthAnchor.constraint(equalToConstant: 36).isActive = true
      v.heightAnchor.constraint(equalToConstant: 36).isActive = true
    }
    if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
    return glass
  }
  func updateEditIcon() {
    let name = editing ? "完成编辑" : "编辑 Markdown"
    let symbol = editing ? "checkmark" : "square.and.pencil"
    let config = NSImage.SymbolConfiguration(pointSize: 17, weight: .medium)
    editButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name)?
      .withSymbolConfiguration(config)
    editButton.setAccessibilityLabel(name)
    editButton.toolTip = name + "  ⌘E"
  }
  func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    [.flexibleSpace, editItem.itemIdentifier]
  }
  func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
    toolbarAllowedItemIdentifiers(toolbar)
  }
  func toolbar(
    _ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
    willBeInsertedIntoToolbar flag: Bool
  ) -> NSToolbarItem? {
    id == editItem.itemIdentifier ? editItem : nil
  }
  func installEditor(_ view: NSView) {
    let bar = NSToolbar(identifier: "NoteActions")
    bar.delegate = self
    bar.displayMode = .iconOnly
    editItem.isBordered = false
    editItem.autovalidates = false
    let holder = NSView(frame: NSRect(x: 0, y: 0, width: 44, height: 52))
    editButton.translatesAutoresizingMaskIntoConstraints = false
    let circle = roundControl(editButton)
    circle.translatesAutoresizingMaskIntoConstraints = false
    holder.addSubview(circle)
    NSLayoutConstraint.activate([
      holder.widthAnchor.constraint(equalToConstant: 44),
      circle.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
      circle.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
    ])
    editItem.view = holder
    win.editControl = holder
    editButton.target = self
    editButton.action = #selector(toggleEditing)
    updateEditIcon()
    win.toolbarStyle = .unified
    win.toolbar = bar
    win.titlebarSeparatorStyle = .none
  }
  @objc func toggleEditing() {
    guard loaded else { return }
    win.makeFirstResponder(web)
    if editing {
      web.evaluateJavaScript("finishBlock()")
      return
    }
    web.evaluateJavaScript(
      "beginInline(\(width),\([15,17,20][size.indexOfSelectedItem]),\(background.indexOfSelectedItem),\(theme.indexOfSelectedItem))"
    )
  }
  func handleEdit(_ kind: String, _ text: String) {
    editing = kind != "done"
    win.inlineEditing = editing
    updateEditIcon()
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
  @objc func selectPaste(_ sender: Any?) {
    if editing {
      NSApp.sendAction(NSSelectorFromString("paste:"), to: nil, from: sender)
    } else {
      pasteText()
    }
  }

  let theme = NSPopUpButton()
  let air = NSButton()
  var service: NSSharingService?
  var sharedURL: URL?
  func prepareShare(_ bytes: Data) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent(
      UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(
      at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let url = folder.appendingPathComponent("笔记长图.png")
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
  func placeGrips() {
    let rect = win.paperFrame
    let h = web.bounds.height
    let top = max(56, rect.minY)
    let bottom = min(h - 80, rect.maxY)
    for (idx, g) in grips.enumerated() {
      g.isHidden = rect.isEmpty || bottom - top < 26
      guard !g.isHidden else { continue }
      let length = min(42, bottom - top - 4)
      let y = max(top + length / 2, min(h * 0.46, bottom - length / 2))
      let x = idx == 0 ? rect.minX : rect.maxX
      g.frame = NSRect(x: x - 6, y: h - y - length / 2, width: 12, height: length)
    }
  }
  let readout = NSTextField(labelWithString: "720")
  var width = 720
  let size = NSPopUpButton()
  let background = NSPopUpButton()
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
    guard message.name == "edge", args.count == 2 else { return }
    width = max(320, min(1440, args[0].intValue))
    adjust(args[1].boolValue)
  }
  var source = "", version = 0, loaded = false
  var rich = "", markdown = ""
  func loadText(_ text: String) {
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
      "笔记长图",
      [
        ("隐藏笔记长图", #selector(NSApplication.hide(_:)), "h"),
        ("退出笔记长图", #selector(NSApplication.terminate(_:)), "q"),
      ], target: NSApp)
    menu("文件", [("关闭窗口", #selector(NSWindow.performClose(_:)), "w")], target: win)
    menu(
      "编辑",
      [
        ("编辑 / 完成", #selector(toggleEditing), "e"), ("粘贴", #selector(selectPaste(_:)), "v"),
        ("复制", #selector(selectCopy(_:)), "c"), ("复制图片", #selector(copyPNG), ""),
        ("复制 Markdown", #selector(copyText), ""),
      ], target: self)
    if let m = bar.items.last?.submenu {
      m.addItem(.separator())
      for (title, action, key) in [
        ("剪切", "cut:", "x"), ("全选", "selectAll:", "a"), ("撤销", "undo:", "z"), ("重做", "redo:", "Z"),
      ] { m.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key) }
    }

    NSApp.mainMenu = bar
    win.title = "笔记长图"
    win.titleVisibility = .hidden
    win.titlebarAppearsTransparent = true
    win.isMovable = true
    win.isMovableByWindowBackground = false
    NSApp.applicationIconImage = NSImage(
      contentsOf: Bundle.main.url(forResource: "NoteShot", withExtension: "icns")!)
    win.minSize = NSSize(width: 320, height: 300)
    win.delegate = self
    win.closeEdit = { [weak self] in self?.web.evaluateJavaScript("finishBlock()") }
    win.center()
    let view = win.contentView!
    let prefs = UserDefaults.standard
    let old = prefs.object(forKey: "option0") as? Int ?? 1
    width = prefs.object(forKey: "paperWidth") as? Int ?? stops[old]
    readout.toolTip = "拖动图片左右边缘调整宽度，按住 ⌥ 取消吸附"
    readout.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
    readout.alignment = .center

    adjust(false)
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
    let widthTitle = NSTextField(labelWithString: "宽度")
    widthTitle.font = .systemFont(ofSize: 12, weight: .medium)
    widthTitle.textColor = .secondaryLabelColor
    background.addItems(withTitles: ["白底", "黑底", "透明"])
    background.selectItem(at: prefs.integer(forKey: "imageBackground"))
    background.isBordered = false
    background.font = .systemFont(ofSize: 13, weight: .medium)
    background.setAccessibilityLabel("图片背景")
    background.toolTip = "图片背景 · 透明模式使用深色文字"
    background.target = self
    background.action = #selector(change)
    theme.addItems(withTitles: ["经典", "Claude", "蓝墨", "速记"])
    theme.selectItem(at: prefs.integer(forKey: "noteTheme"))
    theme.isBordered = false
    theme.font = .systemFont(ofSize: 13, weight: .medium)
    theme.setAccessibilityLabel("排版主题")
    theme.toolTip = "排版主题"
    theme.target = self
    theme.action = #selector(change)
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
    let left = group([theme, background], spacing: 9)
    let center = group([widthTitle, readout], spacing: 6)
    let right = group([size, airGlass], spacing: 12)
    status.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    size.isBordered = false
    size.toolTip = "正文字号"
    size.font = .systemFont(ofSize: 13, weight: .medium)
    let glass = NSGlassEffectView()
    win.toolbarGlass = glass
    glass.cornerRadius = 24
    if #available(macOS 27.0, *) { glass.effectIsInteractive = true }
    let panel = NSView()
    glass.contentView = panel
    win.isOpaque = false
    win.backgroundColor = .clear
    let backdrop = NSVisualEffectView()
    backdrop.material = .underWindowBackground
    backdrop.blendingMode = .behindWindow
    backdrop.state = .active
    web.underPageBackgroundColor = .clear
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
        line.heightAnchor.constraint(equalToConstant: 18),
      ])
      g.contentView = base
      view.addSubview(g, positioned: .below, relativeTo: glass)
    }
    installEditor(view)
    let barWidth = glass.widthAnchor.constraint(equalToConstant: 406)
    let middle = center.centerXAnchor.constraint(equalTo: panel.centerXAnchor)
    middle.priority = .defaultHigh
    let inset = left.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 17)
    win.resizeUI = { [weak self, weak view] in
      guard let self, let view else { return }
      let w = view.bounds.width
      let compact = w < 448
      barWidth.constant = min(406, w - 20, 300 + max(0, w - 320) * 0.55)
      widthTitle.isHidden = compact
      inset.constant = compact ? 8 : 17
      left.spacing = compact ? 3 : 9
      right.spacing = compact ? 5 : 12
      for (i, t) in ["小字 15", "正文 17", "大字 20"].enumerated() {
        let label = compact ? String(t.suffix(2)) : t
        if self.size.item(at: i)?.title != label { self.size.item(at: i)?.title = label }
      }
      for b in [self.size, self.theme, self.background] {
        b.font = .systemFont(ofSize: compact ? 12 : 13, weight: .medium)
      }
    }
    center.detachesHiddenViews = true
    win.resizeUI?()
    for group in [left, center, right] {
      panel.addSubview(group)
      group.centerYAnchor.constraint(equalTo: panel.centerYAnchor).isActive = true
    }
    NSLayoutConstraint.activate([
      backdrop.topAnchor.constraint(equalTo: view.topAnchor),
      backdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      backdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      backdrop.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      web.topAnchor.constraint(equalTo: view.topAnchor),
      web.leadingAnchor.constraint(equalTo: view.leadingAnchor),
      web.trailingAnchor.constraint(equalTo: view.trailingAnchor),
      web.bottomAnchor.constraint(equalTo: view.bottomAnchor),
      glass.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -18),
      glass.centerXAnchor.constraint(equalTo: web.centerXAnchor), barWidth,
      glass.heightAnchor.constraint(equalToConstant: 48),
      middle,
      inset,
      left.trailingAnchor.constraint(lessThanOrEqualTo: center.leadingAnchor, constant: -5),
      right.leadingAnchor.constraint(greaterThanOrEqualTo: center.trailingAnchor, constant: 5),
      right.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -6),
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
    readout.stringValue = String(width)
    readout.textColor = .labelColor
    if !final && loaded && stops.contains(width) { readout.textColor = .systemOrange }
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
    UserDefaults.standard.set(theme.indexOfSelectedItem, forKey: "noteTheme")
    UserDefaults.standard.set(background.indexOfSelectedItem, forKey: "imageBackground")
    UserDefaults.standard.set(size.indexOfSelectedItem, forKey: "option1")
    if !source.isEmpty { render() }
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
      if editing { return }
      win.paperFrame = .zero
      placeGrips()
      web.evaluateJavaScript(
        "viewport.style.display='none';document.getElementById('start').style.display='flex';previous='';current=0"
      )
      return
    }
    let mode = background.indexOfSelectedItem
    let args: [String: Any] = [
      "edited": edited, "theme": theme.indexOfSelectedItem, "html": rich, "mode": mode,
      "src": source, "width": width, "size": [15, 17, 20][size.indexOfSelectedItem],
    ]
    Task { @MainActor in
      do {
        let result: Any = try await withCheckedThrowingContinuation { cont in
          web.callAsyncJavaScript(
            "const text=edited ? src : restoreTables(src,html);return [text,await layout(text,width,size,mode,theme,edited)]",
            arguments: args, in: nil, in: .page
          ) { cont.resume(with: $0) }
        }
        guard ticket == version, let pair = result as? [Any], let values = pair.last as? [NSNumber]
        else { return }
        markdown = pair[0] as? String ?? source
        let r = values.map { CGFloat($0.doubleValue) }
        let config = WKPDFConfiguration()
        config.allowTransparentBackground = mode == 2
        config.rect = CGRect(x: r[0], y: r[1], width: r[2], height: r[3])
        let pdf = try await web.pdf(configuration: config)
        guard ticket == version else { return }
        let data = await Task.detached { encode(pdf, mode) }.value
        guard ticket == version else { return }
        guard let data = data else {
          inform("图片过长，请分段粘贴")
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
  let scale = min(2, 32000 / b.height)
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
