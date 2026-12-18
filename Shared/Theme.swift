import SwiftUI

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// A color that follows Light and Dark Mode.
    init(_ swatch: Swatch) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? swatch.dark : swatch.light)
        })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}

/// One color token: its value in Light and in Dark Mode.
struct Swatch: Equatable {
    let light: UInt32
    let dark: UInt32

    init(_ light: UInt32, dark: UInt32) {
        self.light = light
        self.dark = dark
    }

    /// Same value in both modes (the focus screen is always dark).
    init(fixed: UInt32) {
        self.init(fixed, dark: fixed)
    }
}

/// Gumption's palette. The rules behind it:
///
/// - Calm, low-arousal base: warm off-white instead of pure white, deep blue-black instead of
///   pure black, so long sessions don't glare and Dark Mode doesn't smear (no #000 / #FFF fields).
/// - One action color (indigo). Everything you can tap to start is indigo; nothing else is.
/// - No red anywhere, no red-adjacent "warning" orange: an ADHD brain reads red as failure.
///   Praise is a warm amber, "saved" is a calm green, attention is amber, never red.
/// - Every text/background pair meets WCAG 2.2 AA (4.5:1, large text 3:1); `PaletteTests` checks it.
/// - Fills that carry text get an explicit `on…` color, so contrast holds in both modes.
enum Palette {
    enum Token {
        static let background = Swatch(0xF7F6F2, dark: 0x0F1017)
        static let surface = Swatch(0xFFFFFF, dark: 0x1A1C26)
        static let surfaceMuted = Swatch(0xEFEEE9, dark: 0x242733)
        static let ink = Swatch(0x1A1B24, dark: 0xF1F1F6)
        static let muted = Swatch(0x585C6B, dark: 0xA4A8B8)
        static let accent = Swatch(0x4F46E5, dark: 0x8C87FF)
        static let onAccent = Swatch(0xFFFFFF, dark: 0x13113A)
        static let accentSoft = Swatch(0xEAE9FD, dark: 0x262457)
        static let accentInk = Swatch(0x3730A3, dark: 0xCFCCFF)
        static let praise = Swatch(0xF5A524, dark: 0xFFC15C)
        static let praiseSoft = Swatch(0xFDF1DA, dark: 0x3A2E14)
        static let praiseInk = Swatch(0x8A5300, dark: 0xFFD08A)
        static let saved = Swatch(0x0F7350, dark: 0x52D1A2)
        static let savedSoft = Swatch(0xDDF3EA, dark: 0x143428)

        static let focusBackground = Swatch(fixed: 0x13152A)
        static let focusSurface = Swatch(fixed: 0x24274A)
        static let focusRing = Swatch(fixed: 0x8C87FF)
        static let onFocusRing = Swatch(fixed: 0x13152A)
        static let focusMuted = Swatch(fixed: 0xB4B8D0)
        static let focusPraise = Swatch(fixed: 0xFFC15C)
        static let breakRing = Swatch(fixed: 0x7FD1B0)
        static let focusText = Swatch(fixed: 0xF4F5FA)
    }

    static let background = Color(Token.background)
    static let surface = Color(Token.surface)
    static let surfaceMuted = Color(Token.surfaceMuted)
    static let ink = Color(Token.ink)
    static let muted = Color(Token.muted)
    static let accent = Color(Token.accent)
    static let onAccent = Color(Token.onAccent)
    static let accentSoft = Color(Token.accentSoft)
    static let accentInk = Color(Token.accentInk)
    /// Icons and fills only. For praise text use `praiseInk`.
    static let praise = Color(Token.praise)
    static let praiseSoft = Color(Token.praiseSoft)
    static let praiseInk = Color(Token.praiseInk)
    static let saved = Color(Token.saved)
    static let savedSoft = Color(Token.savedSoft)

    // Focus and break screens are always dark: less visual noise, the timer is the brightest thing.
    static let focusBackground = Color(Token.focusBackground)
    static let focusSurface = Color(Token.focusSurface)
    static let focusRing = Color(Token.focusRing)
    static let onFocusRing = Color(Token.onFocusRing)
    static let focusMuted = Color(Token.focusMuted)
    static let focusPraise = Color(Token.focusPraise)
    static let breakRing = Color(Token.breakRing)
    static let focusText = Color(Token.focusText)
}

/// WCAG 2.x contrast math, used by tests to keep the palette accessible.
enum Contrast {
    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ value: UInt32) -> Double {
            let c = Double(value) / 255
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel((hex >> 16) & 0xFF) + 0.7152 * channel((hex >> 8) & 0xFF) + 0.0722 * channel(hex & 0xFF)
    }

    static func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let (l1, l2) = (luminance(a), luminance(b))
        return (max(l1, l2) + 0.05) / (min(l1, l2) + 0.05)
    }
}

enum AppSettings {
    static let sessionMinutesKey = "settings.sessionMinutes"
    static let breakMinutesKey = "settings.breakMinutes"
    /// Optional 30-second warm-up before a session starts. Off by default (two taps to focus).
    static let warmUpKey = "settings.warmUp"
    static let defaultSessionMinutes = 10
    static let defaultBreakMinutes = 5
}

struct PrimaryButtonStyle: ButtonStyle {
    var tint: Color = Palette.accent
    var foreground: Color = Palette.onAccent

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(.title3, design: .rounded, weight: .heavy))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.65)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 60)
            .foregroundStyle(foreground)
            .background(tint, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

struct SectionLabel: View {
    let text: LocalizedStringKey
    var color: Color = Palette.muted

    var body: some View {
        Text(text)
            .textCase(.uppercase)
            .font(.footnote.weight(.semibold))
            .tracking(0.5)
            .foregroundStyle(color)
    }
}

/// Ring timer shared by focus and break screens. Reads only timestamps (D2).
struct RingTimer: View {
    let timer: FocusTimer
    var ring: Color = Palette.focusRing
    var caption: String?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = timer.remaining(at: context.date)
            ZStack {
                Circle().fill(Palette.focusSurface)
                // A filled wedge that shrinks: how much is left is visible without reading numbers.
                Wedge(fraction: timer.fractionRemaining(at: context.date)).fill(ring)
                Circle().fill(Palette.focusBackground).padding(34)
                VStack(spacing: 4) {
                    Text(FocusTimer.format(remaining))
                        .font(.system(size: 46, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .foregroundStyle(Palette.focusText)
                    if let caption {
                        Text(caption).font(.subheadline).foregroundStyle(Palette.focusMuted)
                            .lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth: 140)
                    }
                }
            }
            .frame(width: 240, height: 240)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(FocusTimer.format(remaining)) left")
        }
    }
}

/// Pie wedge from 12 o'clock, clockwise.
struct Wedge: Shape {
    var fraction: Double
    func path(in rect: CGRect) -> Path {
        var path = Path()
        guard fraction > 0 else { return path }
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(center: center, radius: min(rect.width, rect.height) / 2, startAngle: .degrees(-90),
                    endAngle: .degrees(-90 + 360 * min(fraction, 1)), clockwise: false)
        path.closeSubpath()
        return path
    }
}

/// Side by side when it fits, stacked with large text: labels are never cut.
struct AdaptiveButtons<Content: View>: View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder var content: Content
    var body: some View {
        if size.isAccessibilitySize { VStack(spacing: 10) { content } } else { HStack(spacing: 12) { content } }
    }
}

/// Cards answer a touch: a small press, no motion with Reduce Motion.
struct PressScale: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : .snappy(duration: 0.15), value: configuration.isPressed)
    }
}
