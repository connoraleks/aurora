import SwiftUI

// The Spines view: books standing spine-out in rows, each row on a board. Every size comes
// from Spines (ios/Shared/Spines.swift) as a share of the shelf's height, the same
// rules the website draws with (src/components/spine-shelf.tsx and the .spine rules in
// globals.css). The colors come from the website (SpineColors).

/// The spine colors of the covers on the bookcases you open, worked out once per cover by the
/// website and kept in cover_palettes, so both apps draw the same spine.
@MainActor @Observable
final class SpineColors {
    static let shared = SpineColors()

    typealias Answer = (palettes: [String: Spines.Palette], pending: Int)

    /// By cover address, as stored.
    private(set) var palettes: [String: Spines.Palette] = [:]
    /// When a bookcase last had all its colors in.
    @ObservationIgnored private var loadedAt: [UUID?: Date] = [:]
    /// The bookcases being asked about now.
    @ObservationIgnored private var loading: [UUID?: Task<Void, Never>] = [:]

    func palette(for item: some BookcaseItem) -> Spines.Palette {
        item.bookcaseCoverAddress.flatMap { palettes[$0] } ?? Spines.fallback(title: item.bookcaseTitle)
    }

    /// The colors for a bookcase (yours when `user` is nil).
    func load(api: AuroraAPI, user: UUID?) async {
        await load(user: user) { try await api.spineColors(user: user) }
    }

    /// The website reads a couple of dozen new covers each time it's asked, so a big shelf asks
    /// a few times. The asking runs in a task of its own: the Library asks again each time the
    /// shelf reloads, which cancels the view's last ask, and the colors must still arrive.
    /// A failed or unfinished ask isn't counted as loaded, so the next reload picks it up.
    func load(user: UUID?, pause: Duration = .seconds(1), ask: @escaping @MainActor () async throws -> Answer) async {
        if let running = loading[user] { return await running.value }
        if let at = loadedAt[user], Date().timeIntervalSince(at) < 600 { return }
        let task = Task { @MainActor in
            defer { loading[user] = nil }
            for _ in 0 ..< 6 {
                guard let answer = try? await ask() else { return }
                palettes.merge(answer.palettes) { _, new in new }
                if answer.pending == 0 {
                    loadedAt[user] = Date()
                    return
                }
                try? await Task.sleep(for: pause)
            }
        }
        loading[user] = task
        await task.value
    }
}

extension AuroraAPI {
    /// The spine colors of a bookcase's covers (yours, or the reader's you name), from the website.
    func spineColors(user: UUID?) async throws -> SpineColors.Answer {
        struct Answer: Decodable {
            let palettes: [String: Spines.Palette]
            let pending: Int
        }
        let token = try await client.auth.session.accessToken
        var request = URLRequest(url: AppConfig.webURL.appending(path: "api/v1/spine-colors"))
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: user.map { ["user": $0.uuidString.lowercased()] } ?? [String: String]())
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else { throw URLError(.badServerResponse) }
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        return (answer.palettes.compactMapValues(Spines.checked), answer.pending)
    }
}

extension Spines {
    /// The tallest a spine stands, in points: the height of a row.
    static func shelfHeight(regular: Bool) -> CGFloat { regular ? 190 : 150 }
}

/// One book standing spine-out: its colors, two bands near the top, the title down the spine
/// in its genre's type and the author's surname at the foot.
struct SpineView: View {
    let layout: Spines.Layout
    let palette: Spines.Palette
    /// The shelf's height in points.
    let shelf: CGFloat

    var body: some View {
        let type = Spines.types[layout.style]!
        let base = Color(UIColor(hex: palette.base))
        let accent = Color(UIColor(hex: palette.accent))
        let ink = Color(UIColor(hex: palette.ink))
        let height = shelf * layout.height
        ZStack(alignment: .top) {
            base
            ForEach(Spines.bands.indices, id: \.self) { i in
                Rectangle().fill(accent).opacity(Spines.bands[i].opacity)
                    .frame(height: shelf * Spines.bandHeight)
                    .offset(y: shelf * Spines.bands[i].top)
            }
            VStack(spacing: 0) {
                let size = shelf * layout.titleSize
                VerticalLines(lines: layout.lines, font: Spines.font(layout.style, size: size), size: size,
                              tracking: type.upper ? size * 0.04 : 0, upper: type.upper, color: ink)
                    .padding(.top, shelf * Spines.titleTop)
                    .padding(.bottom, shelf * Spines.titleBottom)
                    .frame(maxHeight: .infinity)
                if let author = layout.author {
                    let size = shelf * layout.authorSize
                    let length = min(CGFloat(author.utf16.count) * Spines.authorAdvance * size + 4, height * 0.4)
                    VStack(spacing: 0) {
                        Rectangle().fill(accent.opacity(0.7)).frame(height: 2)
                        VerticalLines(lines: [author], font: .system(size: size, weight: .semibold), size: size, tracking: size * 0.06, upper: true,
                                      color: ink.opacity(0.88))
                            .frame(height: length)
                            .padding(.top, 6)
                            .padding(.bottom, 8)
                    }
                    .padding(.top, 4)
                }
            }
            // The light on a round spine: darker at both edges, a soft shine just left of center.
            LinearGradient(stops: [
                .init(color: .black.opacity(0.38), location: 0),
                .init(color: .white.opacity(0.10), location: 0.18),
                .init(color: .white.opacity(0.02), location: 0.40),
                .init(color: .black.opacity(0.05), location: 0.70),
                .init(color: .black.opacity(0.42), location: 1),
            ], startPoint: .leading, endPoint: .trailing)
            .allowsHitTesting(false)
        }
        .frame(width: shelf * layout.width, height: height)
        .clipShape(UnevenRoundedRectangle(topLeadingRadius: 2, bottomLeadingRadius: 1, bottomTrailingRadius: 1, topTrailingRadius: 2, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 2, y: 2)
    }
}

/// Lines of text set down a spine (turned a quarter clockwise, read top to bottom, the
/// first line on the right), each cut short with an ellipsis if it doesn't fit.
private struct VerticalLines: View {
    let lines: [String]
    let font: Font
    let size: CGFloat
    let tracking: CGFloat
    let upper: Bool
    let color: Color

    var body: some View {
        GeometryReader { g in
            VStack(spacing: 0) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(font)
                        .tracking(tracking)
                        .textCase(upper ? .uppercase : nil)
                        .foregroundStyle(color)
                        .lineLimit(1)
                        // Shrink a little before cutting short (the size is worked out from the
                        // title's length, and some faces run wider than that guess).
                        .minimumScaleFactor(0.7)
                        .truncationMode(.tail)
                        .frame(width: g.size.height, height: size * Spines.lineHeight)
                }
            }
            .frame(width: g.size.height, height: g.size.width)
            .rotationEffect(.degrees(90))
            .frame(width: g.size.width, height: g.size.height)
        }
        .accessibilityHidden(true)
    }
}

/// A book of the series you don't have yet: an empty dashed spine.
struct MissingSpineView: View {
    let title: String
    let layout: Spines.Layout
    let shelf: CGFloat
    /// On a shelf with a back it's filled in, with light text, so it reads whatever the back is.
    @Environment(\.shelfBackPaint) private var back

    var body: some View {
        let ink = back == nil ? Theme.inkMuted : ShelfBackPaint.ink(0.88)
        VStack(spacing: 4) {
            Text("+").font(.system(size: 14, weight: .semibold))
            VerticalLines(lines: [title], font: .system(size: 11), size: 11, tracking: 0, upper: false, color: ink)
                .frame(maxHeight: .infinity)
        }
        .foregroundStyle(ink)
        .padding(.vertical, 8)
        .frame(width: shelf * max(layout.width, 0.16), height: shelf * layout.height)
        .background { if let back { RoundedRectangle(cornerRadius: 2, style: .continuous).fill(back.from) } }
        .overlay {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .strokeBorder(back == nil ? Theme.lineStrong : ShelfBackPaint.ink(0.62), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
    }
}

/// One thing standing on a spine shelf: a spine, a stack of them, an empty series slot or a
/// keepsake, and how wide it is.
struct SpinePiece: Identifiable {
    let id: String
    /// The width it takes on a row (a keepsake's narrowest: it widens into room that's left).
    let width: CGFloat
    /// How tall it stands, for the soft shade behind the row; 0 for a keepsake, which casts its own.
    let height: CGFloat
    let content: AnyView
}

/// Rows of spines, as many as fit across, each standing on a board (or a plain ledge with no
/// shelf style). Every row is a shelf's height tall.
struct SpineShelf: View {
    let shelf: CGFloat
    let board: ShelfLook.Material?
    let pieces: [SpinePiece]
    /// Shelf back: behind every row that has a board.
    @Environment(\.shelfBackPaint) private var shelfBack
    @State private var width: CGFloat = 0

    var body: some View {
        let back = board == nil ? nil : shelfBack
        let rows = Self.rows(pieces.map(\.width), width: width > 0 ? width : 340, gap: 2)
        let spacing = back?.rise ?? 22
        // With a back the next row starts right under the board, so the rows make one bookcase.
        VStack(alignment: .leading, spacing: spacing) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, row in
                VStack(spacing: 0) {
                    HStack(alignment: .bottom, spacing: 2) {
                        ForEach(row.map { pieces[$0] }) { $0.content }
                    }
                    .padding(.horizontal, 4)
                    // minWidth 0: when the window narrows (Split View, folding the Duo) the rows reflow
                    // instead of holding the page at its old width.
                    .frame(minWidth: 0, maxWidth: .infinity, minHeight: shelf, maxHeight: shelf, alignment: .bottomLeading)
                    .background {
                        // A panel is as wide as the board, from a little above the tallest spine down to it.
                        if let back, back.shade == nil { ShelfBackView(paint: back, joined: i > 0).padding(.top, -back.rise).padding(.horizontal, -6) }
                    }
                    if let board {
                        ShelfBoard(material: board).padding(.horizontal, -6)
                    } else {
                        PlainLedge()
                    }
                }
            }
        }
        // The soft shade goes behind all the rows, so one row's never falls on the board above it.
        .background(alignment: .topLeading) {
            if let shade = back?.shade {
                VStack(alignment: .leading, spacing: spacing + ShelfLook.boardHeight) {
                    ForEach(rows.indices, id: \.self) { i in
                        SpineShades(spines: rows[i].map { CGSize(width: pieces[$0].width, height: pieces[$0].height) }, color: shade)
                            .frame(height: shelf, alignment: .bottomLeading)
                    }
                }
                .padding(.leading, 4)
            }
        }
        // Room above the first row for its back.
        .padding(.top, back?.rise ?? 0)
        .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { width = $0 }
    }

    /// Which pieces go on each row: in order, as many as fit across `width`.
    static func rows(_ widths: [CGFloat], width: CGFloat, gap: CGFloat) -> [[Int]] {
        var rows: [[Int]] = []
        var row: [Int] = []
        var used: CGFloat = 0
        let room = width - 8
        for (i, w) in widths.enumerated() {
            if !row.isEmpty, used + gap + w > room {
                rows.append(row)
                row = []
                used = 0
            }
            used += (row.isEmpty ? 0 : gap) + w
            row.append(i)
        }
        if !row.isEmpty { rows.append(row) }
        return rows
    }
}

/// The ledge under a row of spines when the bookcase has no shelf style: in the theme's colors.
private struct PlainLedge: View {
    var body: some View {
        Rectangle()
            .fill(Theme.lineStrong)
            .overlay(alignment: .top) { Rectangle().fill(Theme.inkFaint).frame(height: ShelfLook.boardTop) }
            .overlay(alignment: .bottom) { Rectangle().fill(Theme.line).frame(height: 1) }
            .frame(height: ShelfLook.boardHeight)
            .accessibilityHidden(true)
    }
}
