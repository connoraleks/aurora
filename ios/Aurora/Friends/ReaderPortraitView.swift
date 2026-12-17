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

/// Paper, ebook and audiobook as shares of one bar: the page's accent, lighter for each smaller share.
private struct FormatBar: View {
    let shares: [ReaderPortrait.FormatShare]
    let tint: Color

    private static let shades: [Double] = [1, 0.6, 0.3]

    var body: some View {
        GeometryReader { geo in
            let gaps = CGFloat(max(0, shares.count - 1)) * 2
            let total = CGFloat(max(1, shares.reduce(0) { $0 + max($1.percent, 2) }))
            HStack(spacing: 2) {
                ForEach(Array(shares.enumerated()), id: \.element.id) { index, share in
                    Rectangle()
                        .fill(tint.opacity(Self.shades[min(index, Self.shades.count - 1)]))
                        .frame(width: max(2, (geo.size.width - gaps) * CGFloat(max(share.percent, 2)) / total))
                }
            }
        }
        .frame(height: 6)
        .frame(maxWidth: 260, alignment: .leading)
        .clipShape(Capsule())
        .accessibilityHidden(true)
    }
}

/// A headline and a few lines the app writes from the reading log. Others see it when they can
/// see the reader's library; the owner also gets a picture of it to share, and a note before
/// there's enough to draw one.
struct ReaderPortraitView: View {
    let portrait: ReaderPortrait
    let isMe: Bool
    let theme: PageTheme
    var onShare: () -> Void = {}

    var body: some View {
        if portrait.isReady || isMe {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("READER PORTRAIT")
                        .font(.caption2.weight(.semibold)).tracking(1.2).foregroundStyle(theme.tint)
                        .accessibilityLabel("Reader portrait")
                        .accessibilityAddTraits(.isHeader)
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
                    let shares = portrait.formatShares
                    PortraitColumns {
                        ForEach(portrait.facts) { fact in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(fact.label).font(.caption).foregroundStyle(Theme.inkMuted)
                                Text(fact.value).font(.subheadline).foregroundStyle(Theme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                if fact.key == .formats, shares.count > 1 {
                                    FormatBar(shares: shares, tint: theme.tint).padding(.top, 4)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("\(fact.label): \(fact.value)")
                        }
                    }
                    Text(isMe && portrait.datesHidden ? "\(ReaderPortrait.caption) \(ReaderPortrait.datesHiddenNote)" : ReaderPortrait.caption)
                        .font(.caption).foregroundStyle(Theme.inkFaint)
                        .fixedSize(horizontal: false, vertical: true)
                    if isMe {
                        Button(action: onShare) {
                            Label("Share as picture", systemImage: "square.and.arrow.up")
                        }
                        .buttonStyle(.smallPill)
                        .frame(minHeight: 44)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()
        }
    }
}
