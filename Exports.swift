import Cocoa
import WebKit
import UniformTypeIdentifiers
import ImageIO

// An image receiver can read PNG data immediately. Finder receives a file
// promise instead, so a cancelled drag leaves nothing on disk.
final class NoteImagePromise: NSFilePromiseProvider {
  override func writableTypes(for pasteboard: NSPasteboard) -> [NSPasteboard.PasteboardType] {
    super.writableTypes(for: pasteboard) + [.png]
  }

  override func pasteboardPropertyList(forType type: NSPasteboard.PasteboardType) -> Any? {
    if type == .png { return userInfo as? Data }
    return super.pasteboardPropertyList(forType: type)
  }
}

private enum ExportError: LocalizedError {
  case changed, unavailable, tooTall
  var errorDescription: String? {
    switch self {
    case .changed: return "内容正在更新，请稍后重试"
    case .unavailable: return "导出失败，请重试"
    case .tooTall: return "图片过长，请使用分段保存"
    }
  }
}

@MainActor
final class NoteExports: NSObject, NSMenuItemValidation, NSDraggingSource, NSFilePromiseProviderDelegate {
  enum Format: String { case png, pdf, parts }

  private unowned let owner: App
  private var saving = false
  private var mouseMonitor: Any?
  private var pendingDrag: NSEvent?
  init(owner: App) { self.owner = owner }

  func install(in menu: NSMenu) {
    func add(_ title: String, _ key: String, _ format: Format) {
      let item = menu.addItem(withTitle: title, action: #selector(save(_:)), keyEquivalent: key)
      item.target = self
      item.representedObject = format
      item.keyEquivalentModifierMask = format == .parts ? [.command, .shift] : .command
    }
    if !menu.items.isEmpty { menu.addItem(.separator()) }
    add("保存 PNG…", "s", .png)
    add("分段保存 PNG…", "S", .parts)
    add("导出 PDF…", "p", .pdf)
    mouseMonitor = NSEvent.addLocalMonitorForEvents(
      matching: [.leftMouseDown, .leftMouseDragged, .leftMouseUp]
    ) { [weak self] event in
      guard let self else { return event }
      return self.handleMouse(event)
    }
  }

  func validateMenuItem(_ item: NSMenuItem) -> Bool {
    owner.loaded && !saving && owner.win.attachedSheet == nil &&
      !owner.source.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private var stem: String {
    let line = owner.markdown.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    let trimmed = line.trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: "#*_~>`.")))
    let title = String(trimmed.prefix(40)).components(separatedBy:
      CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/:\\|"))).joined(separator: "-")
    return title.isEmpty ? "NoteShot" : title
  }

  @objc private func save(_ item: NSMenuItem) {
    guard let kind = item.representedObject as? Format, validateMenuItem(item) else { return }
    if owner.editPending { owner.render() }
    let version = owner.version
    let panel: NSSavePanel
    if kind == .parts {
      let directory = NSOpenPanel()
      directory.canChooseDirectories = true
      directory.canChooseFiles = false
      directory.allowsMultipleSelection = false
      directory.prompt = "分段保存"
      directory.message = "选择保存位置。将新建文件夹，按顺序保存分段图片。"
      panel = directory
    } else {
      panel = NSSavePanel()
      panel.allowedContentTypes = [kind == .pdf ? .pdf : .png]
      panel.nameFieldStringValue = stem + "." + kind.rawValue
    }
    panel.canCreateDirectories = true
    saving = true
    panel.beginSheetModal(for: owner.win) { [weak self] result in
      guard let self else { return }
      guard result == .OK, let url = panel.url else { self.saving = false; return }
      Task { @MainActor in
        defer { self.saving = false }
        do {
          guard self.owner.version == version else { throw ExportError.changed }
          let count = try await self.write(kind, to: url)
          self.owner.inform(kind == .parts ? "已保存 \(count) 张图片" : "已保存 " + url.lastPathComponent)
        } catch {
          self.owner.inform((error as? ExportError)?.errorDescription ?? "保存失败，请检查目标位置")
        }
      }
    }
  }

  // Use the exact PDF backing the output layout. Each slice is requested
  // individually so exporting does not require a giant clipboard bitmap.
  func write(_ kind: Format, to destination: URL) async throws -> Int {
    let ticket = owner.version, mode = owner.background.selectedSegment
    func verify() throws {
      if owner.version != ticket || owner.editPending { throw ExportError.changed }
    }
    try verify()
    if kind == .png, let bytes = owner.png {
      try await Task.detached { try bytes.write(to: destination, options: .atomic) }.value
      return 1
    }
    let script = "noteExportPlan('\(kind.rawValue)',\(owner.width),\(mode))"
    guard let value = try await owner.web.evaluateJavaScript(script) as? [[NSNumber]],
          value.count == 2, value[0].count == 4, value[1].count >= 2 else { throw ExportError.changed }
    let bounds = value[0].map { CGFloat($0.doubleValue) }
    let cuts = value[1].map { CGFloat($0.doubleValue) }
    guard cuts.first == 0, cuts.last == bounds[3] else { throw ExportError.unavailable }
    if kind == .png && bounds[3] * 0.85 > 32000 { throw ExportError.tooTall }
    let count = cuts.count - 1
    let title = stem
    let fm = FileManager.default
    let folder = destination.appendingPathComponent(".NoteShot-\(UUID())", isDirectory: true)
    if kind == .parts {
      try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }
    defer { if kind == .parts { try? fm.removeItem(at: folder) } }
    var pages: [Data] = []
    for index in 0..<count {
      try verify()
      guard cuts[index + 1] > cuts[index] else { throw ExportError.unavailable }
      let config = WKPDFConfiguration()
      config.allowTransparentBackground = mode == 2
      config.rect = CGRect(x: bounds[0], y: bounds[1] + cuts[index],
                           width: bounds[2], height: cuts[index + 1] - cuts[index])
      let page = try await owner.web.pdf(configuration: config)
      try verify()
      if kind == .pdf { pages.append(page); continue }
      let bytes = try await Task.detached {
        let data = try vectorDocument([page], mode: mode, first: index == 0, last: index + 1 == count)
        guard let bytes = encode(data, mode) else { throw ExportError.tooTall }
        return bytes
      }.value
      try verify()
      let url = kind == .parts
        ? folder.appendingPathComponent(String(format: "NoteShot-%03d.png", index + 1)) : destination
      try await Task.detached { try bytes.write(to: url, options: .atomic) }.value
    }
    if kind == .pdf {
      let bytes = try await Task.detached { [pages] in try vectorDocument(pages, mode: mode) }.value
      try verify()
      try await Task.detached { try bytes.write(to: destination, options: .atomic) }.value
    }
    if kind == .parts {
      try verify()
      var final = destination.appendingPathComponent(title, isDirectory: true)
      var suffix = 2
      while fm.fileExists(atPath: final.path) {
        final = destination.appendingPathComponent("\(title) \(suffix)", isDirectory: true)
        suffix += 1
      }
      try fm.moveItem(at: folder, to: final)
    }
    return count
  }

  // A regular drag starts in the paper's padding. Option also permits
  // dragging from the text. Never take a resize grip, an edit or a control.
  func canDrag(at point: NSPoint, option: Bool) -> Bool {
    guard !owner.editing, !saving, owner.png != nil, owner.win.attachedSheet == nil,
          !owner.win.shouldMove(at: point), let content = owner.win.contentView,
          let hit = content.hitTest(content.convert(point, from: nil)),
          hit === owner.web || hit.isDescendant(of: owner.web) else { return false }
    let local = content.convert(point, from: nil)
    let p = NSPoint(x: local.x, y: content.bounds.height - local.y)
    let frame = owner.win.paperFrame
    guard frame.insetBy(dx: 12, dy: 0).contains(p) else { return false }
    let scale = frame.width / CGFloat(owner.width)
    return option || !frame.insetBy(dx: 36 * scale, dy: 30 * scale).contains(p)
  }

  private func handleMouse(_ event: NSEvent) -> NSEvent? {
    guard event.window === owner.win else { return event }
    if event.type == .leftMouseDown {
      pendingDrag = nil
      guard event.clickCount == 1, event.modifierFlags.intersection([.control, .shift, .command]).isEmpty,
            canDrag(at: event.locationInWindow, option: event.modifierFlags.contains(.option)) else { return event }
      pendingDrag = event
      return nil
    }
    guard let down = pendingDrag else { return event }
    if event.type == .leftMouseUp {
      pendingDrag = nil
      // Preserve normal clicks (e.g. editing a blank paper margin).
      owner.win.sendEvent(down)
      return event
    }
    let start = down.locationInWindow, now = event.locationInWindow
    guard hypot(now.x - start.x, now.y - start.y) >= 4 else { return nil }
    pendingDrag = nil
    guard let data = owner.png, let view = owner.win.contentView else { return event }
    let promise = NoteImagePromise(fileType: UTType.png.identifier, delegate: self)
    promise.userInfo = data
    let item = NSDraggingItem(pasteboardWriter: promise)
    let image = thumbnail(data)
    let p = view.convert(now, from: nil)
    item.setDraggingFrame(NSRect(x: p.x - image.size.width / 2, y: p.y - image.size.height / 2,
                                width: image.size.width, height: image.size.height), contents: image)
    view.beginDraggingSession(with: [item], event: event, source: self)
    return nil
  }

  private func thumbnail(_ data: Data) -> NSImage {
    let options: [CFString: Any] = [kCGImageSourceThumbnailMaxPixelSize: 384,
                                    kCGImageSourceCreateThumbnailFromImageAlways: true]
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
          cg.height <= cg.width * 10 else { return NSWorkspace.shared.icon(for: .png) }
    return NSImage(cgImage: cg, size: NSSize(width: CGFloat(cg.width) / 2, height: CGFloat(cg.height) / 2))
  }

  func draggingSession(_ session: NSDraggingSession,
                       sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
    context == .outsideApplication ? .copy : []
  }

  func filePromiseProvider(_ provider: NSFilePromiseProvider, fileNameForType type: String) -> String {
    "NoteShot.png"
  }

  nonisolated func filePromiseProvider(_ provider: NSFilePromiseProvider, writePromiseTo url: URL,
                                       completionHandler: @escaping (Error?) -> Void) {
    do {
      guard let data = provider.userInfo as? Data else { throw ExportError.unavailable }
      try data.write(to: url, options: .withoutOverwriting)
      completionHandler(nil)
    } catch { completionHandler(error) }
  }
}

// Pass single pages through untouched. For long documents, add paper margins
// at internal boundaries and draw the PDF pages directly into a PDF context.
private func vectorDocument(_ pages: [Data], mode: Int, first: Bool = true, last: Bool = true) throws -> Data {
  if pages.count == 1 && first && last { return pages[0] }
  let result = NSMutableData()
  guard let consumer = CGDataConsumer(data: result),
        let context = CGContext(consumer: consumer, mediaBox: nil, nil) else { throw ExportError.unavailable }
  for (index, data) in pages.enumerated() {
    guard let source = CGDataProvider(data: data as CFData), let doc = CGPDFDocument(source),
          let page = doc.page(at: 1) else { throw ExportError.unavailable }
    let top: CGFloat = first && index == 0 ? 0 : 34
    let bottom: CGFloat = last && index == pages.count - 1 ? 0 : 34
    let rect = page.getBoxRect(.mediaBox)
    var media = CGRect(x: 0, y: 0, width: rect.width, height: rect.height + top + bottom)
    let box = Data(bytes: &media, count: MemoryLayout<CGRect>.size)
    context.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
    if mode != 2 {
      context.setFillColor(gray: mode == 1 ? 0 : 1, alpha: 1)
      context.fill(media)
    }
    context.translateBy(x: -rect.minX, y: bottom - rect.minY)
    context.drawPDFPage(page)
    context.endPDFPage()
  }
  context.closePDF()
  return result as Data
}
