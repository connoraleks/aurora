import SwiftUI
import UIKit

/// What Book Worms shows in the Share sheet: reading, then the place it saved with an Undo, or a
/// question when it isn't sure. Only drawn here; the share extension's `ShareModel` does the work.
/// Kept in Shared so the app's picture run can show each state (ShowcaseSheets).
struct AudibleShareView: View {
    /// A book under "Which book?".
    struct Row: Identifiable, Equatable {
        let choice: AudibleLog.Choice
        let title: String
        let cover: UIImage?
        var id: UUID { choice.id }
    }

    enum Screen: Equatable {
        case reading
        case saving
        case which([Row])
        case earlier(title: String, place: AudibleLog.Place, percent: Double)
        /// `canUndo`: a log was just saved, and can be taken back.
        case result(AudibleShare.Result, canUndo: Bool)
    }

    enum Action: Equatable {
        case done, undo, moveBack, keep
        case pick(AudibleLog.Choice)
    }

    let screen: Screen
    var cover: UIImage?
    var act: (Action) -> Void

    /// The largest text sizes leave out the cover, the icon and the hint: the place saved has to
    /// fit over the buttons without scrolling.
    @Environment(\.dynamicTypeSize) private var typeSize
    private var large: Bool { typeSize.isAccessibilitySize }

    /// Book Worms' accent (Theme.accent in the app).
    private let accent = Color(UIColor { $0.userInterfaceStyle == .dark
        ? UIColor(red: 0xF0 / 255, green: 0xB7 / 255, blue: 0x68 / 255, alpha: 1)
        : UIColor(red: 0x8D / 255, green: 0x41 / 255, blue: 0x21 / 255, alpha: 1) })

    var body: some View {
        VStack(spacing: 20) {
            // Centered while it fits; the largest text sizes scroll instead of being cut.
            GeometryReader { space in
                ScrollView {
                    content
                        .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
            }
            buttons
        }
        .padding(24)
        .frame(maxWidth: 520)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.systemGroupedBackground))
        .animation(.easeOut(duration: 0.2), value: screen)
    }

    @ViewBuilder private var content: some View {
        switch screen {
        case .reading: waiting("Reading your screenshot…")
        case .saving: waiting("Saving your place…")
        case .which(let rows): which(rows)
        case .earlier(let title, let place, let percent):
            message(icon: "arrow.uturn.backward.circle.fill", tint: accent, title: title, text: AudibleShare.earlier(place, at: percent))
        case .result(let result, _):
            message(icon: result.kind == .problem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill",
                    tint: result.kind == .problem ? .orange : accent, title: result.title, text: result.message)
        }
    }

    private func waiting(_ text: String) -> some View {
        VStack(spacing: 20) {
            ProgressView().controlSize(.large)
            Text(text)
                .font(.headline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    private func message(icon: String, tint: Color, title: String, text: String) -> some View {
        VStack(spacing: 14) {
            if let cover, !large {
                Image(uiImage: cover)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 180)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .shadow(radius: 8, y: 4)
                    .accessibilityHidden(true)
            }
            if !large {
                Image(systemName: icon)
                    .font(.system(size: 34, weight: .semibold))
                    .foregroundStyle(tint)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(text)
                .font(.body)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    private func which(_ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(AudibleShare.whichBook)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            if !large {
                Text("Tap the one you're listening to.")
                    .font(.body)
                    .foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                Button { act(.pick(row.choice)) } label: { label(row) }
                    .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ row: Row) -> some View {
        HStack(spacing: 14) {
            if !large {
                Group {
                    if let cover = row.cover {
                        Image(uiImage: cover).resizable().scaledToFill()
                    } else {
                        Image(systemName: "book.closed.fill").foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color(.tertiarySystemFill))
                    }
                }
                .frame(width: 40, height: 60)
                .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(row.title).font(.headline).foregroundStyle(.primary)
                Text(AudibleLog.summary(row.choice.place)).font(.subheadline).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 60, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(Rectangle())
    }

    // MARK: - Buttons

    @ViewBuilder private var buttons: some View {
        switch screen {
        case .reading, .saving: EmptyView()
        case .which: quiet(AudibleShare.noneOfThese, .done)
        case .earlier(_, _, let percent):
            pair(quiet(AudibleShare.keep(percent), .keep), strong(AudibleShare.moveBack, .moveBack))
        case .result(_, canUndo: true): pair(quiet(AudibleShare.undo, .undo), strong("Done", .done))
        case .result: strong("Done", .done)
        }
    }

    /// Side by side, or one above the other when the words don't fit.
    private func pair(_ first: some View, _ second: some View) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { first; second }
            VStack(spacing: 12) { second; first }
        }
    }

    private func strong(_ title: String, _ action: Action) -> some View {
        // Dark words on Night's light accent.
        Button { act(action) } label: { words(title).foregroundStyle(Color(.systemBackground)) }
            .buttonStyle(.borderedProminent)
            .tint(accent)
    }

    private func quiet(_ title: String, _ action: Action) -> some View {
        Button { act(action) } label: { words(title) }
            .buttonStyle(.bordered)
            .tint(accent)
    }

    private func words(_ title: String) -> some View {
        Text(title)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .frame(maxWidth: .infinity, minHeight: 50)
    }
}
