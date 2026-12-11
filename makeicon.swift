import AppKit

// Draws the app icon at 1024px and writes it to argv[1].
let size: CGFloat = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
let gc = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = gc
let ctx = gc.cgContext

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func withShadow(_ color: NSColor, blur: CGFloat, dy: CGFloat, _ draw: () -> Void) {
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: dy), blur: blur, color: color.cgColor)
    draw()
    ctx.restoreGState()
}

// --- Tile (macOS icon grid: 824pt squircle inside 1024) ---
let tileRect = NSRect(x: 100, y: 100, width: 824, height: 824)
let tile = NSBezierPath(roundedRect: tileRect, xRadius: 186, yRadius: 186)
withShadow(NSColor.black.withAlphaComponent(0.35), blur: 28, dy: -12) {
    rgb(20, 22, 40).setFill()
    tile.fill()
}
NSGradient(colors: [rgb(58, 66, 140), rgb(28, 30, 70), rgb(12, 12, 28)], atLocations: [0, 0.5, 1], colorSpace: .sRGB)!
    .draw(in: tile, angle: -90)

ctx.saveGState()
tile.addClip()
// Soft glow behind the monitor
NSGradient(colors: [rgb(90, 170, 255, 0.45), rgb(90, 170, 255, 0)])!
    .draw(fromCenter: NSPoint(x: 512, y: 560), radius: 0, toCenter: NSPoint(x: 512, y: 560), radius: 430, options: [])
// Top highlight
NSGradient(colors: [NSColor.white.withAlphaComponent(0.16), NSColor.white.withAlphaComponent(0)])!
    .draw(in: NSRect(x: 100, y: 700, width: 824, height: 224), angle: -90)
ctx.restoreGState()

// --- Stand ---
let neck = NSBezierPath()
neck.move(to: NSPoint(x: 462, y: 392))
neck.line(to: NSPoint(x: 562, y: 392))
neck.line(to: NSPoint(x: 580, y: 300))
neck.line(to: NSPoint(x: 444, y: 300))
neck.close()
NSGradient(colors: [rgb(120, 126, 140), rgb(196, 202, 214)])!.draw(in: neck, angle: -90)
let base = NSBezierPath(roundedRect: NSRect(x: 352, y: 268, width: 320, height: 40), xRadius: 20, yRadius: 20)
withShadow(NSColor.black.withAlphaComponent(0.5), blur: 18, dy: -8) {
    rgb(210, 214, 224).setFill()
    base.fill()
}
NSGradient(colors: [rgb(232, 235, 242), rgb(170, 176, 190)])!.draw(in: base, angle: -90)

// --- Monitor bezel ---
let bezelRect = NSRect(x: 196, y: 380, width: 632, height: 404)
let bezel = NSBezierPath(roundedRect: bezelRect, xRadius: 40, yRadius: 40)
withShadow(NSColor.black.withAlphaComponent(0.55), blur: 36, dy: -16) {
    rgb(220, 224, 232).setFill()
    bezel.fill()
}
NSGradient(colors: [rgb(244, 246, 250), rgb(186, 192, 204)])!.draw(in: bezel, angle: -90)

// --- Screen ---
let screenRect = bezelRect.insetBy(dx: 22, dy: 22)
let screen = NSBezierPath(roundedRect: screenRect, xRadius: 22, yRadius: 22)
NSGradient(colors: [rgb(10, 16, 30), rgb(6, 9, 18)])!.draw(in: screen, angle: -90)

ctx.saveGState()
screen.addClip()

// Terminal prompt + lines
let green = rgb(74, 222, 128)
let dim = rgb(148, 163, 184, 0.75)
let left = screenRect.minX + 44
var y = screenRect.maxY - 78

let chevron = NSBezierPath()
chevron.move(to: NSPoint(x: left, y: y + 30))
chevron.line(to: NSPoint(x: left + 26, y: y + 13))
chevron.line(to: NSPoint(x: left, y: y - 4))
chevron.lineWidth = 13
chevron.lineCapStyle = .round
chevron.lineJoinStyle = .round
withShadow(green.withAlphaComponent(0.8), blur: 16, dy: 0) {
    green.setStroke()
    chevron.stroke()
    green.setFill()
    NSBezierPath(roundedRect: NSRect(x: left + 50, y: y + 1, width: 190, height: 24), xRadius: 12, yRadius: 12).fill()
}

let rows: [(CGFloat, NSColor)] = [(330, dim), (250, dim), (390, dim), (170, dim)]
for (w, color) in rows {
    y -= 54
    color.setFill()
    NSBezierPath(roundedRect: NSRect(x: left, y: y + 2, width: w, height: 20), xRadius: 10, yRadius: 10).fill()
}
// Block cursor after the last line
withShadow(green.withAlphaComponent(0.8), blur: 14, dy: 0) {
    green.setFill()
    NSBezierPath(roundedRect: NSRect(x: left + 190, y: y - 4, width: 20, height: 32), xRadius: 4, yRadius: 4).fill()
}

// Live indicator
let red = rgb(255, 69, 58)
withShadow(red.withAlphaComponent(0.9), blur: 22, dy: 0) {
    red.setFill()
    NSBezierPath(ovalIn: NSRect(x: screenRect.maxX - 82, y: screenRect.maxY - 80, width: 40, height: 40)).fill()
}

// Glass reflection
let glare = NSBezierPath()
glare.move(to: NSPoint(x: screenRect.minX, y: screenRect.maxY))
glare.line(to: NSPoint(x: screenRect.maxX, y: screenRect.maxY))
glare.line(to: NSPoint(x: screenRect.maxX, y: screenRect.maxY - 60))
glare.curve(to: NSPoint(x: screenRect.minX, y: screenRect.minY + 110),
            controlPoint1: NSPoint(x: screenRect.midX + 80, y: screenRect.maxY - 90),
            controlPoint2: NSPoint(x: screenRect.minX + 120, y: screenRect.midY + 20))
glare.close()
NSGradient(colors: [NSColor.white.withAlphaComponent(0.10), NSColor.white.withAlphaComponent(0.01)])!
    .draw(in: glare, angle: -90)
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
