import Cocoa
import WebKit

@MainActor final class PaperPreview: NSObject, NSMenuItemValidation {
  private unowned let app: App
  private let testing: Bool
  private let hint = NoticeGlass()
  private let label = NSTextField(labelWithString: "")
  private var hintDismissal: DispatchWorkItem?
  private var snap: Int?
  private(set) var resizing = false
  private(set) var darkGrid: Bool
  private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

  init(_ app: App, testing: Bool) {
    self.app = app
    self.testing = testing
    darkGrid = !testing && UserDefaults.standard.bool(forKey: "previewDarkGrid")
  }
  func install(on bar: NSMenu) {
    let menu = NSMenu(title: "显示")
    func add(_ title: String, _ action: Selector, _ key: String) {
      menu.addItem(withTitle: title, action: action, keyEquivalent: key).target = self
    }
    add("放大预览", #selector(larger), "+")
    add("缩小预览", #selector(smaller), "-")
    add("适应窗口", #selector(fit), "0")
    menu.addItem(.separator())
    add("使用推荐图片宽度", #selector(suggestWidth), "r")
    add("透明预览使用深色棋盘格", #selector(toggleGrid), "")
    bar.addItem(withTitle: menu.title, action: nil, keyEquivalent: "").submenu = menu
    app.win.acceptsMouseMovedEvents = true
    app.win.preview = self
    label.alignment = .center
    label.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
    label.textColor = .labelColor
    let base = NSView()
    base.addSubview(label)
    hint.contentView = base
    hint.cornerRadius = 14
    hint.alphaValue = 0
  }
  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    if item.action == #selector(toggleGrid) {
      item.state = darkGrid ? .on : .off
      return true
    }
    return !app.source.isEmpty && app.loaded
  }
  func applyGrid() {
    app.web.evaluateJavaScript("document.documentElement.classList.toggle('dark-grid', \(darkGrid))")
  }
  @objc func toggleGrid() {
    darkGrid.toggle()
    if !testing { UserDefaults.standard.set(darkGrid, forKey: "previewDarkGrid") }
    applyGrid()
  }
  @objc func suggestWidth() {
    let ticket = app.version
    app.web.evaluateJavaScript("suggestNoteWidth()") { [weak self] value, _ in
      guard let self, let n = value as? NSNumber, ticket == app.version else { return }
      let width = min(1440, max(320, n.intValue))
      if width != app.width {
        app.width = width
        app.adjust(true)
      }
      measurement("推荐宽度  \(width)")
    }
  }
  private func measurement(_ text: String, hold: Bool = false) {
    hintDismissal?.cancel()
    if hint.superview == nil { app.win.contentView?.addSubview(hint) }
    label.stringValue = text
    let w = max(62, ceil(label.intrinsicContentSize.width) + 24)
    hint.frame = NSRect(x: floor((app.web.bounds.width - w) / 2), y: app.web.bounds.height - 46,
                        width: w, height: 28)
    label.frame = NSRect(x: 0, y: (28 - label.intrinsicContentSize.height)/2,
                         width: w, height: label.intrinsicContentSize.height)
    hint.alphaValue = 1
    if hold { return }
    let task = DispatchWorkItem { [weak self] in
      guard let self else { return }
      NSAnimationContext.runAnimationGroup {
        $0.duration = self.reduceMotion ? 0 : 0.15
        self.hint.animator().alphaValue = 0
      }
    }
    hintDismissal = task
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.72, execute: task)
  }
  func edge(_ width: Int, final: Bool, snapped: Bool) {
    if snapped && snap != width && !testing {
      NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    snap = snapped && !final ? width : nil
    if resizing == final {
      resizing = !final
      NSAnimationContext.runAnimationGroup {
        $0.duration = self.reduceMotion ? 0 : 0.14
        $0.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.92, 0.32, 1.22)
        app.placeGrips(animate: !self.reduceMotion)
      }
    }
    measurement("宽度  \(width)", hold: !final)
  }
  private func zoom(_ factor: Double, at p: NSPoint? = nil) {
    guard app.loaded, !app.win.paperFrame.isEmpty, !resizing, factor.isFinite else { return }
    let a = p ?? NSPoint(x: app.web.bounds.midX, y: app.web.bounds.midY)
    app.web.evaluateJavaScript("zoomPreview(\(factor),\(a.x),\(a.y))") { [weak self] value, _ in
      guard let self, let number = value as? NSNumber else { return }
      measurement(number.intValue == 100 ? "适应窗口" : "\(number.intValue)%")
    }
  }
  @objc func larger() { zoom(1.2) }
  @objc func smaller() { zoom(1/1.2) }
  @objc func fit() { zoom(0) }

  func reset() {
    hintDismissal?.cancel()
    hint.alphaValue = 0
    resizing = false
    snap = nil
  }
  func handle(_ event: NSEvent) -> Bool {
    guard event.type == .smartMagnify || event.type == .magnify,
          app.loaded, !app.win.paperFrame.isEmpty, app.win.attachedSheet == nil else { return false }
    let p = app.web.convert(event.locationInWindow, from: nil)
    let at = NSPoint(x: p.x, y: app.web.isFlipped ? p.y : app.web.bounds.height - p.y)
    if event.type == .smartMagnify { zoom(-1, at: at) }
    else if event.magnification != 0 { zoom(max(0.2, 1 + Double(event.magnification)), at: at) }
    return true
  }
}
