// Renders the app icon (light, dark, tinted) at 1024 px with CoreGraphics. No dependencies.
// Usage: swift tools/icon/make_icon.swift Gumption/Resources/Assets.xcassets/AppIcon.appiconset
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."

func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

enum Variant { case light, dark, tinted }

func render(_ variant: Variant, to name: String) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let full = CGRect(x: 0, y: 0, width: size, height: size)

    // Background
    switch variant {
    case .light:
        let g = CGGradient(colorsSpace: space, colors: [rgb(0x6159F2), rgb(0x3A32C2)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: CGFloat(size), y: 0), options: [])
    case .dark:
        let g = CGGradient(colorsSpace: space, colors: [rgb(0x23264A), rgb(0x0F1017)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: CGFloat(size)), end: CGPoint(x: CGFloat(size), y: 0), options: [])
    case .tinted:
        ctx.setFillColor(rgb(0x000000))
        ctx.fill(full)
    }

    // A timer ring that has started, with a play button inside: "start, and time is visible".
    let ringTrack: CGColor, ring: CGColor, play: CGColor, spark: CGColor
    switch variant {
    case .light: (ringTrack, ring, play, spark) = (rgb(0xFFFFFF, 0.18), rgb(0xFFFFFF), rgb(0xFFFFFF), rgb(0xFFC15C))
    case .dark: (ringTrack, ring, play, spark) = (rgb(0x8C87FF, 0.22), rgb(0x8C87FF), rgb(0xF4F5FA), rgb(0xFFC15C))
    case .tinted: (ringTrack, ring, play, spark) = (rgb(0xFFFFFF, 0.2), rgb(0xFFFFFF, 0.85), rgb(0xFFFFFF), rgb(0xFFFFFF))
    }
    let center = CGPoint(x: 512, y: 512)
    let r: CGFloat = 318, line: CGFloat = 92
    ctx.setLineWidth(line)
    ctx.setLineCap(.round)
    ctx.setStrokeColor(ringTrack)
    ctx.addArc(center: center, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()
    // Progress arc from 12 o'clock, clockwise, about two thirds.
    let startAngle = CGFloat.pi / 2
    let endAngle = startAngle - .pi * 2 * 0.68
    ctx.setStrokeColor(ring)
    ctx.addArc(center: center, radius: r, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    ctx.strokePath()
    // The spark at the head of the arc.
    let head = CGPoint(x: center.x + r * cos(endAngle), y: center.y + r * sin(endAngle))
    ctx.setFillColor(spark)
    ctx.fillEllipse(in: CGRect(x: head.x - 74, y: head.y - 74, width: 148, height: 148))
    // Rounded play triangle, optically centered.
    let tri = CGMutablePath()
    let cx: CGFloat = 536, h: CGFloat = 300, w: CGFloat = 262
    let a = CGPoint(x: cx - w / 2, y: 512 + h / 2), b = CGPoint(x: cx - w / 2, y: 512 - h / 2), c = CGPoint(x: cx + w / 2, y: 512)
    tri.move(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2))
    tri.addArc(tangent1End: b, tangent2End: c, radius: 40)
    tri.addArc(tangent1End: c, tangent2End: a, radius: 40)
    tri.addArc(tangent1End: a, tangent2End: b, radius: 40)
    tri.closeSubpath()
    ctx.addPath(tri)
    ctx.setFillColor(play)
    ctx.fillPath()

    let image = ctx.makeImage()!
    let url = URL(fileURLWithPath: out).appendingPathComponent(name)
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    CGImageDestinationFinalize(dest)
    print("wrote", url.path)
}

render(.light, to: "icon-1024.png")
render(.dark, to: "icon-1024-dark.png")
render(.tinted, to: "icon-1024-tinted.png")
