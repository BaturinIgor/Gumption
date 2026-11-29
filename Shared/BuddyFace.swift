import SwiftUI

/// The buddies from the app icon. Drawn in code, so they stay sharp at any size and can blink.
/// Motion is small, rare and off with Reduce Motion: they keep company, they don't compete for attention.
struct BuddyFace: View {
    enum Mood { case calm, happy }
    var mood: Mood = .calm
    var small = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var blink = false

    var body: some View {
        GeometryReader { geo in
            let w = min(geo.size.width, geo.size.height / (small ? 1.15 : 1.35))
            let h = w * (small ? 1.15 : 1.35)
            ZStack {
                UnevenRoundedRectangle(topLeadingRadius: w / 2, bottomLeadingRadius: w * 0.22,
                                       bottomTrailingRadius: w * 0.22, topTrailingRadius: w / 2, style: .continuous)
                    .fill(small ? Color(hex: 0xFFC15C) : Color(hex: 0xB9B4FF))
                VStack(spacing: w * 0.09) {
                    HStack(spacing: w * 0.2) { eye(w); eye(w) }
                    Smile().stroke(Color(hex: 0x1C1A3A), style: StrokeStyle(lineWidth: w * 0.06, lineCap: .round))
                        .frame(width: w * (mood == .happy ? 0.34 : 0.22), height: w * (mood == .happy ? 0.15 : 0.08))
                }
                .offset(y: -h * 0.04)
            }
            .frame(width: w, height: h)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityHidden(true)
        .task {
            guard !reduceMotion else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(Double.random(in: 4...8)))
                withAnimation(.easeInOut(duration: 0.09)) { blink = true }
                try? await Task.sleep(for: .milliseconds(130))
                withAnimation(.easeInOut(duration: 0.09)) { blink = false }
            }
        }
    }

    private func eye(_ w: CGFloat) -> some View {
        Capsule().fill(Color(hex: 0x1C1A3A))
            .frame(width: w * 0.11, height: w * 0.19)
            .scaleEffect(y: blink ? 0.12 : 1)
    }

    private struct Smile: Shape {
        func path(in r: CGRect) -> Path {
            var p = Path()
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: r.midX, y: r.maxY * 2))
            return p
        }
    }
}

/// Both buddies side by side, for the moments that deserve it.
struct BuddyPair: View {
    var mood: BuddyFace.Mood = .happy
    var body: some View {
        HStack(alignment: .bottom, spacing: -6) {
            BuddyFace(mood: mood, small: false).frame(width: 104, height: 140).rotationEffect(.degrees(-4), anchor: .bottom)
            BuddyFace(mood: mood).frame(width: 78, height: 90).rotationEffect(.degrees(6), anchor: .bottom)
        }
        .accessibilityHidden(true)
    }
}
