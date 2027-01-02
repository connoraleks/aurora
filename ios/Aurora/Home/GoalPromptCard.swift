import SwiftUI

/// "Fill your 2027 shelf", in December and January: the same card and words as the website's
/// GoalPrompt. It stands a book on a shelf for each one in the goal as you pick the number. Once the
/// goal is set it shows that shelf with the spots still to fill, until you leave Home. Closing it
/// puts it away on the website too. Its words and drawing are worked out in `GoalShelf`.
struct GoalPromptCard: View {
    let year: Int
    let startsLater: Bool
    /// Books finished the year before (nil when the website doesn't say).
    let lastYear: Int?
    /// Books finished in the goal's year so far, and the one being read.
    let finished: Int
    let book: GoalShelf.Current?
    /// The goal, once it was set here.
    let goal: Int?
    /// The number picked so far. Home keeps it, because folding the phone builds the card anew.
    @Binding var picked: Int?
    let onSet: (Int) async throws -> Void
    /// Pages or hours: the goal editor.
    let onOtherUnit: () -> Void
    let onClose: () -> Void

    /// Where Home scrolls back to once the goal is set.
    static let titleID = "goal-card-title"

    @State private var isSaving = false
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    /// While a number is being picked; a goal that's set shows its spots until Change.
    private var isPicking: Bool { goal == nil || picked != nil }
    private var books: Int { picked ?? goal ?? GoalShelf.start(lastYear: lastYear) }

    private var title: String {
        isPicking ? "Fill your \(String(year)) shelf" : "\(YearGoalChoice(unit: .books, target: books).text) in \(String(year))"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                Spacer()
                CardCloseButton(label: "Hide reading goal card", action: onClose)
            }
            .padding(.horizontal, 20)
            .padding(.top, 20)
            .padding(.bottom, 14)
            .id(Self.titleID)
            GoalShelfView(books: books, spots: isPicking ? nil : GoalShelf.spots(books: books, finished: finished, percent: startsLater ? nil : book?.percent))
            Group {
                if isPicking { picking } else { done }
            }
            .padding(20)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(padding: 0)
    }

    private func pick(_ books: Int) {
        let books = GoalShelf.clamp(books)
        guard books != self.books else { return }
        Haptics.select()
        Motion.run { picked = books }
    }

    // MARK: - Picking

    private var picking: some View {
        VStack(alignment: .leading, spacing: 16) {
            let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            row {
                number.frame(maxWidth: .infinity, alignment: .leading)
                HStack(spacing: 8) {
                    step("minus", "One book fewer", by: -1)
                    step("plus", "One book more", by: 1)
                }
            }
            picks
            if startsLater { Text("It starts January 1.").font(.subheadline).foregroundStyle(Theme.inkMuted) }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    setButton
                    Spacer(minLength: 0)
                    otherUnit
                }
                VStack(alignment: .leading, spacing: 4) {
                    setButton
                    otherUnit
                }
            }
            if failed {
                Text("Couldn't save your goal. Check your connection and try again.")
                    .font(.subheadline).foregroundStyle(Theme.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var rate: String { GoalShelf.rate(books) }
    private var versus: String? { GoalShelf.versus(books, year: year, lastYear: lastYear, soFar: startsLater) }

    private var number: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(String(books)).font(Theme.display(44)).monospacedDigit().rollsNumber(books)
                Text(GoalUnit.books.name(books)).font(.body.weight(.medium))
            }
            .foregroundStyle(Theme.ink)
            .lineLimit(1)
            VStack(alignment: .leading, spacing: 0) {
                Text(rate)
                if let versus { Text(versus) }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Goal for \(String(year))")
        .accessibilityValue([YearGoalChoice(unit: .books, target: books).text, rate, versus].compactMap(\.self).joined(separator: ", "))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: pick(books + 1)
            case .decrement: pick(books - 1)
            @unknown default: break
            }
        }
    }

    /// A round − or +, which keeps going while it's held down.
    private func step(_ symbol: String, _ label: String, by change: Int) -> some View {
        Button { pick(books + change) } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                .frame(width: 44, height: 44)
                .background(Circle().fill(Theme.surfaceSunken))
                .overlay(Circle().stroke(Theme.fieldEdge))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .buttonRepeatBehavior(.enabled)
        .disabled(GoalShelf.clamp(books + change) == books)
        .accessibilityLabel(label)
    }

    private var picks: some View {
        let offered = GoalShelf.picks(year: year, lastYear: lastYear)
        let columns = typeSize.isAccessibilitySize ? 1 : typeSize >= .xxLarge ? 2 : offered.count
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columns), spacing: 8) {
            ForEach(offered) { offer in
                let isOn = offer.books == books
                Button { pick(offer.books) } label: {
                    VStack(spacing: 2) {
                        Text(String(offer.books)).font(.body.weight(.semibold))
                        Text(offer.says).font(.caption).minimumScaleFactor(0.8)
                    }
                    .lineLimit(1)
                    .foregroundStyle(Theme.ink)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(isOn ? Theme.accentSoft : Theme.surfaceSunken))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(isOn ? Theme.accent : Theme.fieldEdge))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(YearGoalChoice(unit: .books, target: offer.books).text), \(offer.says)")
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private var setButton: some View {
        Button("Set my goal") {
            isSaving = true
            failed = false
            Task {
                do { try await onSet(books) } catch { failed = true }
                isSaving = false
            }
        }
        .buttonStyle(.pill)
        .disabled(isSaving)
    }

    private var otherUnit: some View { quiet("Pages or hours", color: Theme.inkMuted, action: onOtherUnit) }

    private func quiet(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundStyle(color)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: - Set

    private var done: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(GoalShelf.next(books: books, finished: finished, book: book, startsLater: startsLater))
                .font(.body).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    rateLine
                    Spacer(minLength: 0)
                    change
                }
                VStack(alignment: .leading, spacing: 4) {
                    rateLine
                    change
                }
            }
            // The button's tap area reaches into the card's padding, not past its words.
            .padding(.bottom, -10)
        }
    }

    private var rateLine: some View { Text(rate).font(.subheadline).foregroundStyle(Theme.inkMuted) }
    private var change: some View { quiet("Change", color: Theme.accent) { Motion.run { picked = books } } }
}

/// A yearly goal as a walnut shelf, from one edge of its card to the other, one book for each
/// (`GoalShelf.layout`). With `spots` the goal is set: every book is an empty spot, as full as its
/// number says. The website draws the same in src/components/goal-shelf.tsx.
struct GoalShelfView: View {
    let books: Int
    var spots: [Double]?
    /// The first books drop in too, as the shelf comes on screen.
    @State private var isStocked = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let height: CGFloat = 122
    private static let board: CGFloat = 8
    private static let side: CGFloat = 20

    var body: some View {
        let (perRow, rows) = GoalShelf.layout(books)
        GeometryReader { space in
            // A wider card has wider books, up to a point: it gets more shelf, not a row of bricks.
            let gap = max(1, min(3, space.size.width * 0.004))
            let fits = (space.size.width - Self.side * 2 - gap * CGFloat(perRow - 1)) / CGFloat(perRow)
            let width = max(1, min(fits, max(20, min(26, space.size.width * 0.04))))
            let row = Self.height / CGFloat(rows.count)
            VStack(spacing: 0) {
                ForEach(rows.indices, id: \.self) { r in
                    HStack(alignment: .bottom, spacing: gap) {
                        if isStocked {
                            ForEach(rows[r].indices, id: \.self) { i in
                                GoalSpineView(spine: rows[r][i], full: spots.map { $0[r * perRow + i] })
                                    .frame(width: width, height: (row - Self.board) * rows[r][i].height)
                                    .transition(drop(i))
                            }
                        }
                    }
                    .padding(.horizontal, Self.side)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                    .padding(.bottom, Self.board)
                    .overlay(alignment: .bottom) {
                        // Its rounded ends are past the card's edges.
                        if let walnut = ShelfLook.Style.walnut.material { ShelfBoard(material: walnut, height: Self.board).padding(.horizontal, -2) }
                    }
                }
            }
        }
        .frame(height: Self.height)
        .background {
            if let wood = ShelfLook.Style.walnut.backWood {
                LinearGradient(colors: [wood.from.color, wood.to.color], startPoint: .top, endPoint: .bottom)
                    .overlay(alignment: .top) {
                        LinearGradient(colors: [.black.opacity(0.4), .clear], startPoint: .top, endPoint: .bottom).frame(height: 20)
                    }
            }
        }
        .clipped()
        .onAppear { Motion.run { isStocked = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spots == nil ? "A shelf with \(books) \(GoalUnit.books.name(books))" : "A shelf with \(books) \(books == 1 ? "spot" : "spots") to fill")
        .accessibilityAddTraits(.isImage)
    }

    /// A book that's new to the shelf comes down onto it, each a moment after the one before.
    private func drop(_ place: Int) -> AnyTransition {
        guard !reduceMotion else { return .identity }
        let falls = AnyTransition.offset(y: -26).combined(with: .opacity)
        return .asymmetric(insertion: falls.animation(Motion.settle.delay(Double(place % 12) * 0.018)), removal: .opacity)
    }
}

/// One book of a goal, or the spot where it will stand, filled from the foot up.
private struct GoalSpineView: View {
    let spine: GoalShelf.Spine
    var full: Double?

    private var shape: UnevenRoundedRectangle { UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2, style: .continuous) }
    private var gilt: some View { Color(red: 1, green: 0.94, blue: 0.84).opacity(0.5).frame(height: 1) }

    var body: some View {
        if let full, full < 1 {
            shape.fill(Self.cream.opacity(0.06))
                .overlay(alignment: .bottom) {
                    GeometryReader { space in
                        Color(spine: spine.color).frame(height: space.size.height * full).frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(Self.cream.opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
        } else {
            // Round in the light, with a thin gilt rule near its head and its foot.
            shape.fill(Color(spine: spine.color))
                .overlay {
                    LinearGradient(stops: [.init(color: .black.opacity(0.3), location: 0), .init(color: .white.opacity(0.12), location: 0.35),
                                           .init(color: .black.opacity(0.22), location: 1)], startPoint: .leading, endPoint: .trailing)
                }
                .overlay(alignment: .top) { gilt.padding(.top, 5) }
                .overlay(alignment: .bottom) { gilt.padding(.bottom, 5) }
                .clipShape(shape)
        }
    }

    private static let cream = Color(red: 0.957, green: 0.937, blue: 0.894)
}
