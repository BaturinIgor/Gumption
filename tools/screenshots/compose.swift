// Composes an App Store screenshot: headline + subtitle on a brand background, the app screen below.
// Usage: swift compose.swift <in.png> <out.png> <title> <subtitle> <theme: indigo|night|warm> [phone|duo-inner|duo-outer]
import AppKit
import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let args = CommandLine.arguments
guard args.count >= 6 else { print("usage: compose in out title subtitle theme"); exit(1) }
let (inPath, outPath, title, subtitle, theme) = (args[1], args[2], args[3], args[4], args[5])

/// Canvas, where the text starts, title size and where the app screen goes, per App Store screenshot size.
struct Canvas {
    var width, height: Int
    var textTop, titleSize, minTitleSize, subtitleSize, titleLines: CGFloat
    var screenWidth, screenTop, radius: CGFloat
}
let canvas: Canvas
switch args.count > 6 ? args[6] : "phone" {
case "duo-inner":
    canvas = Canvas(width: 2853, height: 2007, textTop: 110, titleSize: 116, minTitleSize: 72, subtitleSize: 56, titleLines: 1,
                    screenWidth: 2160, screenTop: 430, radius: 90)
case "duo-outer":
    canvas = Canvas(width: 1398, height: 2034, textTop: 100, titleSize: 100, minTitleSize: 60, subtitleSize: 48, titleLines: 2,
                    screenWidth: 1020, screenTop: 560, radius: 90)
default:
    canvas = Canvas(width: 1320, height: 2868, textTop: 170, titleSize: 104, minTitleSize: 64, subtitleSize: 54, titleLines: 2,
                    screenWidth: 1040, screenTop: 760, radius: 120)
}
let W = canvas.width, H = canvas.height
let space = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!

// Background
let colors: [CGColor]
let titleColor: CGColor, subColor: CGColor, accent: CGColor
switch theme {
case "night":
    colors = [rgb(0x24274A), rgb(0x0F1017)]; titleColor = rgb(0xF4F5FA); subColor = rgb(0xB4B8D0); accent = rgb(0xFFC15C)
case "warm":
    colors = [rgb(0xFDF1DA), rgb(0xF7F6F2)]; titleColor = rgb(0x1A1B24); subColor = rgb(0x585C6B); accent = rgb(0x4F46E5)
default:
    colors = [rgb(0x6159F2), rgb(0x3A32C2)]; titleColor = rgb(0xFFFFFF); subColor = rgb(0xFFFFFF, 0.82); accent = rgb(0xFFC15C)
}
let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(H)), end: CGPoint(x: CGFloat(W), y: 0), options: [])

// Soft glow behind the phone
ctx.saveGState()
let glowColor = theme == "warm" ? rgb(0xFFC15C) : rgb(0x8C87FF)
let glow = CGGradient(colorsSpace: space, colors: [glowColor.copy(alpha: 0.35)!, glowColor.copy(alpha: 0)!] as CFArray, locations: [0, 1])!
let glowCenter = CGPoint(x: CGFloat(W) / 2, y: CGFloat(H) - 1300)
ctx.drawRadialGradient(glow, startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: 1000, options: [])
ctx.restoreGState()

// Text
func roundedFont(_ size: CGFloat, _ weight: NSFont.Weight) -> CTFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    let desc = base.fontDescriptor.withDesign(.rounded) ?? base.fontDescriptor
    return (NSFont(descriptor: desc, size: size) ?? base) as CTFont
}

func draw(_ text: String, font: CTFont, color: CGColor, rect: CGRect, lineSpacing: CGFloat) -> CGFloat {
    let para = NSMutableParagraphStyle()
    para.alignment = .center
    para.lineBreakMode = .byWordWrapping
    para.lineSpacing = lineSpacing
    let attr = NSAttributedString(string: text, attributes: [
        .font: font, .foregroundColor: NSColor(cgColor: color)!, .paragraphStyle: para,
    ])
    let setter = CTFramesetterCreateWithAttributedString(attr)
    let fit = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil,
                                                           CGSize(width: rect.width, height: .greatestFiniteMagnitude), nil)
    let frameRect = CGRect(x: rect.minX, y: rect.maxY - fit.height, width: rect.width, height: fit.height)
    let frame = CTFramesetterCreateFrame(setter, CFRange(), CGPath(rect: frameRect, transform: nil), nil)
    CTFrameDraw(frame, ctx)
    return fit.height
}

// Shrink the title until it fits.
var titleSize = canvas.titleSize
let textWidth = CGFloat(W) - 160
var titleFont = roundedFont(titleSize, .heavy)
while titleSize > canvas.minTitleSize {
    titleFont = roundedFont(titleSize, .heavy)
    let attr = NSAttributedString(string: title, attributes: [.font: titleFont])
    let setter = CTFramesetterCreateWithAttributedString(attr)
    let size = CTFramesetterSuggestFrameSizeWithConstraints(setter, CFRange(), nil,
                                                            CGSize(width: textWidth, height: .greatestFiniteMagnitude), nil)
    if size.height <= titleSize * (canvas.titleLines + 0.5) { break }
    titleSize -= 6
}
let top = CGFloat(H) - canvas.textTop
let titleHeight = draw(title, font: titleFont, color: titleColor,
                       rect: CGRect(x: 80, y: 0, width: textWidth, height: top), lineSpacing: 0)
_ = draw(subtitle, font: roundedFont(canvas.subtitleSize, .semibold), color: subColor,
         rect: CGRect(x: 100, y: 0, width: CGFloat(W) - 200, height: top - titleHeight - 34), lineSpacing: 6)

// The app screen, rounded like the device, bleeding off the bottom.
guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: inPath) as CFURL, nil),
      let shot = CGImageSourceCreateImageAtIndex(src, 0, nil) else { print("cannot read", inPath); exit(1) }
let phoneWidth = canvas.screenWidth
let phoneHeight = phoneWidth * CGFloat(shot.height) / CGFloat(shot.width)
let phoneTop = CGFloat(H) - canvas.screenTop
let phoneRect = CGRect(x: (CGFloat(W) - phoneWidth) / 2, y: phoneTop - phoneHeight, width: phoneWidth, height: phoneHeight)
let radius = canvas.radius
let bezel: CGFloat = 22
let bezelRect = phoneRect.insetBy(dx: -bezel, dy: -bezel)

ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -30), blur: 80, color: rgb(0x000000, 0.35))
ctx.addPath(CGPath(roundedRect: bezelRect, cornerWidth: radius + bezel, cornerHeight: radius + bezel, transform: nil))
ctx.setFillColor(rgb(0x111218))
ctx.fillPath()
ctx.restoreGState()

ctx.saveGState()
ctx.addPath(CGPath(roundedRect: phoneRect, cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.clip()
ctx.interpolationQuality = .high
ctx.draw(shot, in: phoneRect)
ctx.restoreGState()

let image = ctx.makeImage()!
let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(dest, image, nil)
CGImageDestinationFinalize(dest)
