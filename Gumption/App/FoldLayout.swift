import SwiftUI

// Layout for the foldable iPhone Duo. A regular iPhone looks the same as before.

/// The list and what is open from it. Side by side on a wide screen (Duo's inner display), pushed on top
/// of the list on a narrow one. `path` is shared, so what is open stays open when the phone folds.
/// Attach sheets and covers outside this container: its inside is rebuilt on a fold and they would close.
struct FoldSplit<Destination: Hashable, Content: View, Detail: View, Fallback: View>: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Binding var path: [Destination]
    @ViewBuilder var content: (_ wide: Bool) -> Content
    @ViewBuilder var detail: (Destination) -> Detail
    /// The right side while nothing is opened.
    @ViewBuilder var fallback: () -> Fallback

    var body: some View {
        // ZStack, not Group: modifiers from outside stay on one container across a fold.
        ZStack {
            if sizeClass == .regular {
                NavigationSplitView(columnVisibility: .constant(.all)) {
                    content(true)
                        .toolbar(removing: .sidebarToggle)
                        .navigationSplitViewColumnWidth(min: 330, ideal: 360, max: 480)
                } detail: {
                    NavigationStack {
                        if let open = path.last {
                            detail(open)
                                .id(open)
                                .toolbar {
                                    ToolbarItem(placement: .cancellationAction) {
                                        Button { path = [] } label: { Label("Close", systemImage: "xmark") }
                                    }
                                }
                        } else {
                            fallback()
                        }
                    }
                }
                .navigationSplitViewStyle(.balanced)
            } else {
                NavigationStack(path: $path) {
                    content(false)
                        .navigationDestination(for: Destination.self) { detail($0) }
                }
            }
        }
    }
}

/// Opens a destination: a push on a narrow screen, the right side on a wide one.
struct OpenLink<Destination: Hashable, Label: View>: View {
    let value: Destination
    /// Set on a wide screen, where a navigation link has no stack to push on.
    var open: ((Destination) -> Void)?
    @ViewBuilder var label: () -> Label

    var body: some View {
        if let open {
            Button { open(value) } label: { label() }
        } else {
            NavigationLink(value: value) { label() }
        }
    }
}

/// The focus screen's three parts: step text, timer, buddy. One under another, or on a wide screen the
/// timer on one side of the fold and the words on the other. A Layout and not an `if`, so folding the
/// phone never recreates the timer or restarts the buddy.
struct FocusLayout: Layout {
    /// Duo's inner display is 669 pt wide upright, where a column looks better, and 951 pt turned.
    var minWidth: CGFloat = 700
    var maxColumn: CGFloat = 560
    var spacing: CGFloat = 22
    var columnSpacing: CGFloat = 32

    private func isWide(_ width: CGFloat, _ subviews: Subviews) -> Bool {
        subviews.count == 3 && width.isFinite && width >= minWidth
    }

    private func height(_ subview: LayoutSubview, _ width: CGFloat) -> CGFloat {
        subview.sizeThatFits(ProposedViewSize(width: width, height: nil)).height
    }

    private func stackHeight(_ heights: [CGFloat]) -> CGFloat {
        let visible = heights.filter { $0 > 0 }
        return visible.reduce(0, +) + spacing * CGFloat(max(0, visible.count - 1))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) -> CGSize {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? maxColumn
        guard isWide(width, subviews) else {
            let column = min(width, maxColumn)
            return CGSize(width: width, height: stackHeight(subviews.map { height($0, column) }))
        }
        let column = (width - columnSpacing) / 2
        let words = stackHeight([height(subviews[0], column), height(subviews[2], column)])
        return CGSize(width: width, height: max(words, height(subviews[1], column)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Void) {
        guard isWide(bounds.width, subviews) else {
            let column = min(bounds.width, maxColumn)
            stack(Array(subviews), x: bounds.midX - column / 2, y: bounds.minY, width: column)
            return
        }
        let column = (bounds.width - columnSpacing) / 2
        let words = [subviews[0], subviews[2]]
        stack([subviews[1]], x: bounds.minX, y: bounds.midY - height(subviews[1], column) / 2, width: column)
        stack(words, x: bounds.minX + column + columnSpacing,
              y: bounds.midY - stackHeight(words.map { height($0, column) }) / 2, width: column)
    }

    private func stack(_ parts: [LayoutSubview], x: CGFloat, y: CGFloat, width: CGFloat) {
        var y = y
        for part in parts {
            let partHeight = height(part, width)
            part.place(at: CGPoint(x: x, y: y), anchor: .topLeading,
                       proposal: ProposedViewSize(width: width, height: partHeight))
            if partHeight > 0 { y += partHeight + spacing }
        }
    }
}

extension View {
    /// Keeps a one-column screen readable on a wide display. Wider than any regular iPhone.
    func readableColumn() -> some View { frame(maxWidth: 560) }
}
