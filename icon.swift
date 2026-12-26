import Cocoa

func rgb(_ value: Int) -> CGColor {
  NSColor(
    srgbRed: CGFloat((value >> 16) & 255) / 255, green: CGFloat((value >> 8) & 255) / 255,
    blue: CGFloat(value & 255) / 255, alpha: 1
  ).cgColor
}

// The two corners and three tapered ink strokes share the same 1254-unit grid.
func drawNote(in g: CGContext, size: Int, dark: Bool) {
  g.saveGState()
  defer { g.restoreGState() }
  g.translateBy(x: 512, y: 512)
  let scale: CGFloat = size <= 32 ? 0.80 : 0.745
  g.scaleBy(x: scale, y: scale)
  g.translateBy(x: -627, y: -623)
  func move(_ x: CGFloat, _ y: CGFloat) { g.move(to: CGPoint(x: x, y: y)) }
  func line(_ x: CGFloat, _ y: CGFloat) { g.addLine(to: CGPoint(x: x, y: y)) }
  func curve(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat, _ x: CGFloat, _ y: CGFloat) {
    g.addCurve(
      to: CGPoint(x: x, y: y), control1: CGPoint(x: a, y: b), control2: CGPoint(x: c, y: d))
  }
  move(286, 312)
  curve(333, 301, 426, 316, 549, 313)
  curve(543, 333, 534, 362, 530, 368)
  curve(527, 373, 397, 378, 362, 387)
  curve(349, 437, 350, 496, 344, 574)
  curve(344, 579, 315, 586, 283, 598)
  curve(282, 493, 273, 316, 286, 312)
  g.closePath()

  move(682, 935)
  curve(687, 918, 694, 879, 701, 878)
  curve(785, 866, 851, 867, 888, 858)
  curve(898, 811, 899, 731, 905, 660)
  curve(915, 657, 958, 646, 968, 648)
  curve(972, 661, 977, 915, 969, 932)
  curve(941, 943, 779, 932, 682, 935)
  g.closePath()

  move(395, 586)
  curve(396, 571, 401, 543, 410, 535)
  curve(433, 513, 836, 403, 883, 407)
  curve(881, 420, 857, 468, 849, 473)
  curve(811, 494, 554, 540, 421, 583)
  curve(409, 586, 395, 590, 395, 586)
  g.closePath()

  move(395, 710)
  curve(397, 692, 403, 665, 416, 658)
  curve(450, 637, 797, 560, 846, 565)
  curve(834, 588, 814, 623, 804, 629)
  curve(777, 642, 618, 659, 435, 704)
  curve(413, 709, 395, 713, 395, 710)
  g.closePath()

  move(410, 833)
  curve(412, 815, 420, 789, 431, 784)
  curve(480, 761, 684, 718, 728, 720)
  curve(719, 736, 694, 774, 684, 779)
  curve(672, 784, 473, 822, 438, 831)
  curve(427, 833, 415, 835, 410, 833)
  g.closePath()

  let ink = rgb(dark ? 0xEF906B : 0xD6704B)
  g.setFillColor(ink)
  if size <= 32 {
    // Keep the thinnest ends legible on non-Retina menu and list icons.
    g.setLineJoin(.round)
    g.setLineWidth(size == 16 ? 23 : 11)
    g.setStrokeColor(ink)
    g.drawPath(using: .fillStroke)
  } else {
    g.fillPath()
  }
}
func drawIcon(_ size: Int, dark: Bool) -> Data {
  let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  let g = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
  let scale = CGFloat(size) / 1024
  g.translateBy(x: 0, y: CGFloat(size))
  g.scaleBy(x: scale, y: -scale)
  let tile = CGPath(
    roundedRect: CGRect(x: 108, y: 108, width: 808, height: 808), cornerWidth: 184,
    cornerHeight: 184, transform: nil)
  g.addPath(tile)
  g.clip()
  let colors = dark ? [rgb(0x37332F), rgb(0x201E1C)] : [rgb(0xFCF7F0), rgb(0xF5EEE5)]
  g.drawLinearGradient(
    CGGradient(colorsSpace: nil, colors: colors as CFArray, locations: nil)!,
    start: CGPoint(x: 512, y: 108), end: CGPoint(x: 512, y: 916), options: [])
  g.addPath(tile)
  g.setStrokeColor(CGColor(gray: dark ? 1 : 0, alpha: dark ? 0.17 : 0.09))
  g.setLineWidth(4)
  g.strokePath()
  drawNote(in: g, size: size, dark: dark)
  return bitmap.representation(using: .png, properties: [:])!
}

// Let macOS encode the legacy small icon slots as well as the Retina sizes.
func packageIcons(dark: Bool) throws {
  let fm = FileManager.default
  let root = URL(fileURLWithPath: fm.currentDirectoryPath)
  let suffix = dark ? "-dark" : ""
  let dir = root.appendingPathComponent("work/\(UUID().uuidString).iconset")
  try fm.createDirectory(at: dir, withIntermediateDirectories: true)
  defer { try? fm.removeItem(at: dir) }
  for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
      let size = points * scale
      let bytes = drawIcon(size, dark: dark)
      let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
      try bytes.write(to: dir.appendingPathComponent(name))
      if points == 512 && scale == 1 {
        try bytes.write(to: root.appendingPathComponent("assets/mark\(suffix).png"))
      }
      if size == 1024 && !dark {
        try bytes.write(to: root.appendingPathComponent("icon.png"))
      }
    }
  }
  let tool = Process()
  tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
  tool.arguments = [
    "-c", "icns", dir.path, "-o", root.appendingPathComponent("assets/NoteShot\(suffix).icns").path,
  ]
  try tool.run()
  tool.waitUntilExit()
  guard tool.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
}
try packageIcons(dark: false)
try packageIcons(dark: true)
