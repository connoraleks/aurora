import SwiftUI

// The reader portrait on a profile. The words are in Domain/ReaderPortrait.swift; the
// website's panel is src/components/reader-portrait.tsx.

/// The portrait's lines: one column on a phone, two when there's room, read across like the
/// website's. Laid out eagerly, like every panel inside the profile's stack.
private struct PortraitColumns: Layout {
    var spacing: CGFloat = 24
    var rowSpacing: CGFloat = 12

    private func frames(width: CGFloat, subviews: Subviews) -> (frames: [CGRect], height: CGFloat) {
        let count = width >= 520 ? 2 : 1
        let columnWidth = (width - spacing * CGFloat(count - 1)) / CGFloat(count)
        var frames: [CGRect] = []
        var y: CGFloat = 0
        for start in stride(from: 0, to: subviews.count, by: count) {
            let row = subviews[start..<min(start + count, subviews.count)]
            let rowHeight = row.map { $0.sizeThatFits(ProposedViewSize(width: columnWidth, height: nil)).height }.max() ?? 0
            for offset in 0..<row.count {
                frames.append(CGRect(x: CGFloat(offset) * (columnWidth + spacing), y: y, width: columnWidth, height: rowHeight))
            }
            y += rowHeight + rowSpacing
        }
        return (frames, max(0, y - rowSpacing))
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        return CGSize(width: width, height: frames(width: width, subviews: subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = frames(width: bounds.width, subviews: subviews).frames
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: frame.width, height: frame.height))
        }
    }
}

/// How they read: a ring with a part for each format, and what each part is beside it.
private struct FormatRing: View {
    let shares: [ReaderPortrait.FormatShare]
    let tint: Color

    private static let width: CGFloat = 12
    /// Biggest share first: the page's accent, the same at half strength, then a quiet gray.
    private func color(_ index: Int) -> Color { [tint, tint.opacity(0.5), Theme.inkFaint][min(index, 2)] }

    /// Where each part starts and ends around the ring, a small gap between them. One format alone is a whole ring.
    private var parts: [(from: Double, to: Double)] {
        // A sliver still shows.
        let sizes = shares.map { Double(max($0.percent, 2)) }
        let total = sizes.reduce(0, +), gap = shares.count > 1 ? 0.016 : 0
        var start = 0.0
        return sizes.map { size in
            defer { start += size / total }
            return (start, max(start + 0.004, start + size / total - gap))
        }
    }

    var body: some View {
        HStack(spacing: 20) {
            ZStack {
                ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                    Circle()
                        .trim(from: part.from, to: part.to)
                        .stroke(color(index), lineWidth: Self.width)
                }
            }
            .rotationEffect(.degrees(-90))
            .padding(Self.width / 2)
            .frame(width: 84, height: 84)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(shares.enumerated()), id: \.element.id) { index, share in
                    HStack(spacing: 8) {
                        Circle().fill(color(index)).frame(width: 10, height: 10)
                        Text("\(share.label) \(share.percent)%").font(.subheadline).monospacedDigit().foregroundStyle(Theme.ink)
                    }
                }
            }
        }
    }
}

/// A headline, how they read as a ring, a few big numbers and the lines those don't say, all
/// written by the app from the reading log. Others see it when they can see the reader's
/// library; the owner also gets a picture of it to share, and a note before there's enough to
/// draw one.
struct ReaderPortraitView: View {
    let portrait: ReaderPortrait
    let isMe: Bool
    let theme: PageTheme
    var onShare: () -> Void = {}

    var body: some View {
        if portrait.isReady || isMe {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text("READER PORTRAIT")
                            .font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(theme.tint)
                            .accessibilityLabel("Reader portrait")
                            .accessibilityAddTraits(.isHeader)
                        Spacer(minLength: 12)
                        if isMe, portrait.isReady {
                            CardCornerButton(symbol: "square.and.arrow.up", label: "Share as picture", action: onShare)
                        }
                    }
                    if portrait.isReady {
                        Text(portrait.headline)
                            .font(theme.font.font(26, weight: .semibold))
                            .foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(ReaderPortrait.emptyNote).font(.footnote).foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                if portrait.isReady {
                    if !(portrait.formatShares.isEmpty && portrait.numbers.isEmpty) {
                        // Side by side where they fit (unfolded), else the numbers under the ring.
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 32) {
                                ring
                                BigNumberRow(numbers: portrait.numbers)
                            }
                            VStack(alignment: .leading, spacing: 16) {
                                ring
                                BigNumbers(numbers: portrait.numbers)
                            }
                        }
                    }
                    let lines = portrait.lines
                    if !lines.isEmpty {
                        PortraitColumns {
                            ForEach(lines) { fact in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fact.label).font(.caption).foregroundStyle(Theme.inkMuted)
                                    Text(fact.value).font(.subheadline).foregroundStyle(Theme.ink)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel("\(fact.label): \(fact.value)")
                            }
                        }
                    }
                    Text(isMe && portrait.datesHidden ? "\(ReaderPortrait.caption) \(ReaderPortrait.datesHiddenNote)" : ReaderPortrait.caption)
                        .font(.caption).foregroundStyle(Theme.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }

    @ViewBuilder private var ring: some View {
        let shares = portrait.formatShares
        if !shares.isEmpty {
            FormatRing(shares: shares, tint: theme.tint)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Format: " + shares.map { "\($0.label) \($0.percent)%" }.joined(separator: ", "))
        }
    }
}
