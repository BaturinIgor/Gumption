// Renders the app icon (light, dark, tinted) at 1024 px: two buddies peeking over the first step,
// one tall and calm, one small and curious. You are not starting alone.
// Usage: swift tools/icon/make_icon.swift <output dir>
import AppKit

func c(_ h: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: 1)
}
func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
    NSBezierPath(ovalIn: NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h)).fill()
}
func at(_ x: CGFloat, _ y: CGFloat, _ deg: CGFloat, _ body: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform(); t.translateX(by: x, yBy: y); t.rotate(byDegrees: deg); t.concat(); body()
    NSGraphicsContext.restoreGraphicsState()
}
struct Look { let bg, big, small, face, step, edge: UInt32 }
let looks: [(String, Look)] = [
    ("icon-1024.png", Look(bg: 0x4F46E5, big: 0xFFF6E4, small: 0xFFC15C, face: 0x1C1A3A, step: 0x2E2A9E, edge: 0x3B35B8)),
    ("icon-1024-dark.png", Look(bg: 0x17162E, big: 0xCFCCFF, small: 0xFFC15C, face: 0x17162E, step: 0x2E2A6E, edge: 0x3F3A94)),
    ("icon-1024-tinted.png", Look(bg: 0x000000, big: 0xFFFFFF, small: 0xB8B8B8, face: 0x101010, step: 0x3A3A3A, edge: 0x555555)),
]
/// Both look at each other: pupils sit toward the neighbour.
func face(_ k: Look, _ w: CGFloat, _ y: CGFloat, _ look: CGFloat) {
    c(k.face).setFill()
    oval(look - w * 0.17, y, w * 0.12, w * 0.20); oval(look + w * 0.17, y, w * 0.12, w * 0.20)
    let s = NSBezierPath(); s.move(to: NSPoint(x: look - w * 0.11, y: y - w * 0.21))
    s.curve(to: NSPoint(x: look + w * 0.11, y: y - w * 0.21), controlPoint1: NSPoint(x: look - w * 0.06, y: y - w * 0.31),
            controlPoint2: NSPoint(x: look + w * 0.06, y: y - w * 0.31))
    s.lineWidth = w * 0.055; s.lineCapStyle = .round; c(k.face).setStroke(); s.stroke()
}
func draw(_ k: Look) {
    c(k.bg).setFill(); NSRect(x: 0, y: 0, width: 1024, height: 1024).fill()
    at(360, 100, 5) {
        c(k.big).setFill(); NSBezierPath(roundedRect: NSRect(x: -255, y: 0, width: 510, height: 780), xRadius: 255, yRadius: 255).fill()
        face(k, 510, 510, 34)
    }
    at(738, 100, -9) {
        c(k.small).setFill(); NSBezierPath(roundedRect: NSRect(x: -190, y: 0, width: 380, height: 530), xRadius: 190, yRadius: 190).fill()
        face(k, 400, 330, -30)
    }
    c(k.step).setFill(); NSRect(x: 0, y: 0, width: 1024, height: 270).fill()
    c(k.edge).setFill(); NSRect(x: 0, y: 238, width: 1024, height: 32).fill()
    for (x, color, w): (CGFloat, UInt32, CGFloat) in [(130, k.big, 120), (430, k.big, 120), (612, k.small, 94), (806, k.small, 94)] {
        c(color).setFill(); NSBezierPath(roundedRect: NSRect(x: x, y: 196, width: w, height: 120), xRadius: w / 2, yRadius: w / 2).fill()
    }
}
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
for (name, look) in looks {
    // Opaque bitmap: the App Store rejects icons with an alpha channel.
    let ctx = CGContext(data: nil, width: 1024, height: 1024, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
    draw(look)
    try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
        .write(to: URL(fileURLWithPath: out).appendingPathComponent(name))
}
