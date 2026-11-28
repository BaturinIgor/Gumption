import XCTest
@testable import Gumption

/// Every text color on every background it is used on meets WCAG AA in both modes.
final class PaletteTests: XCTestCase {
    typealias T = Palette.Token

    private func assertContrast(_ fg: Swatch, on bg: Swatch, atLeast minimum: Double,
                                _ name: String, file: StaticString = #filePath, line: UInt = #line) {
        let light = Contrast.ratio(fg.light, bg.light)
        let dark = Contrast.ratio(fg.dark, bg.dark)
        XCTAssertGreaterThanOrEqual(light, minimum, "\(name) light: \(light)", file: file, line: line)
        XCTAssertGreaterThanOrEqual(dark, minimum, "\(name) dark: \(dark)", file: file, line: line)
    }

    func testBodyText() {
        for bg in [T.background, T.surface, T.surfaceMuted] {
            assertContrast(T.ink, on: bg, atLeast: 7, "ink")
            assertContrast(T.muted, on: bg, atLeast: 4.5, "muted")
            assertContrast(T.accent, on: bg, atLeast: 4.5, "accent text")
            assertContrast(T.saved, on: bg, atLeast: 4.5, "saved text")
            assertContrast(T.praiseInk, on: bg, atLeast: 4.5, "praise text")
        }
    }

    func testFilledControls() {
        assertContrast(T.onAccent, on: T.accent, atLeast: 4.5, "primary button")
        assertContrast(T.accentInk, on: T.accentSoft, atLeast: 4.5, "soft button")
        assertContrast(T.praiseInk, on: T.praiseSoft, atLeast: 4.5, "praise chip")
        assertContrast(T.saved, on: T.savedSoft, atLeast: 4.5, "saved chip")
    }

    func testFocusScreen() {
        assertContrast(T.focusText, on: T.focusBackground, atLeast: 7, "focus text")
        assertContrast(T.focusMuted, on: T.focusBackground, atLeast: 4.5, "focus muted")
        assertContrast(T.focusMuted, on: T.focusSurface, atLeast: 4.5, "focus muted on surface")
        assertContrast(T.focusPraise, on: T.focusBackground, atLeast: 4.5, "focus praise")
        assertContrast(T.onFocusRing, on: T.focusRing, atLeast: 4.5, "done button")
        assertContrast(T.focusText, on: T.focusSurface, atLeast: 7, "stuck button")
        assertContrast(T.focusRing, on: T.focusSurface, atLeast: 3, "ring against track")
        assertContrast(T.breakRing, on: T.focusSurface, atLeast: 3, "break ring against track")
    }

    /// No token may be red-hued (hue under 20° or over 340° with real saturation).
    func testNoRed() {
        let all: [Swatch] = [T.background, T.surface, T.surfaceMuted, T.ink, T.muted, T.accent, T.onAccent,
                             T.accentSoft, T.accentInk, T.praise, T.praiseSoft, T.praiseInk, T.saved, T.savedSoft,
                             T.focusBackground, T.focusSurface, T.focusRing, T.onFocusRing, T.focusMuted,
                             T.focusPraise, T.breakRing, T.focusText]
        for hex in all.flatMap({ [$0.light, $0.dark] }) {
            let r = Double((hex >> 16) & 0xFF) / 255, g = Double((hex >> 8) & 0xFF) / 255, b = Double(hex & 0xFF) / 255
            let maxC = max(r, g, b), minC = min(r, g, b), delta = maxC - minC
            guard delta > 0.25, maxC == r else { continue }
            var hue = 60 * ((g - b) / delta)
            if hue < 0 { hue += 360 }
            XCTAssertFalse(hue < 20 || hue > 340, String(format: "#%06X is red", hex))
        }
    }
}
