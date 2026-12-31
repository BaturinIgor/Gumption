// Checks a raw simulator screenshot: not blank, and the expected kind of screen.
// Usage: check <png> <scene>; exit 0 if it looks right, 1 if not.
import AppKit
let args = CommandLine.arguments
guard let rep = NSBitmapImageRep(data: try! Data(contentsOf: URL(fileURLWithPath: args[1]))) else { exit(1) }
let scene = args[2]
let w = rep.pixelsWide, h = rep.pixelsHigh
func lum(_ x: Int, _ y: Int) -> Double {
    guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return 0 }
    return 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
}
// Variance over a grid in the content area (below the status bar).
var values: [Double] = []
for gy in stride(from: h / 5, to: h * 9 / 10, by: h / 40) {
    for gx in stride(from: w / 10, to: w * 9 / 10, by: w / 30) { values.append(lum(gx, gy)) }
}
let mean = values.reduce(0, +) / Double(values.count)
let variance = values.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(values.count)
if variance < 0.002 { print("blank"); exit(1) }
// Focus and stuck sit on the dark focus screen; the top of the screen must be dark.
let top = lum(w / 2, h / 8)
// Still sliding in: a light strip of the home screen shows above it.
if ["focus", "stuck"].contains(scene), lum(w / 2, 4) > 0.3 { print("still opening"); exit(1) }
switch scene {
case "focus": if top > 0.3 { print("not focus"); exit(1) }
case "stuck":
    // The sheet covers the bottom; the focus screen shows above it.
    if top > 0.3 { print("not stuck"); exit(1) }
    if lum(w / 2, h * 3 / 4) < 0.5 { print("no sheet"); exit(1) }
case "pick", "detail", "week", "home": break
default: break
}
print("ok")
