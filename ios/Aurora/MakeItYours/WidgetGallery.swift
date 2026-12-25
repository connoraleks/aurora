import SwiftUI

/// The widgets worth showing off, with the names and sizes iOS's own widget list gives them. The
/// pictures are the real widgets, from the same renders as docs/widgets.
enum WidgetPicture: String, CaseIterable, Identifiable {
    case continueReading = "ContinueReading"
    case bookshelf = "Bookshelf"
    case bookAndStats = "BookAndStats"
    case cover = "Cover"
    case todaysRings = "TodaysRings"
    case readingGoal = "ReadingGoal"

    var id: String { rawValue }
    var image: String { "WidgetPicture-\(rawValue)" }

    var name: String {
        switch self {
        case .continueReading: "Continue reading"
        case .bookshelf: "Bookshelf"
        case .bookAndStats: "Book and stats"
        case .cover: "Cover"
        case .todaysRings: "Today's rings"
        case .readingGoal: "Reading goal"
        }
    }

    var detail: String {
        switch self {
        case .continueReading: "Your book, how far along you are and how long is left."
        case .bookshelf: "The books you finish this year, or any shelf you pick."
        case .bookAndStats: "Your book with your streak, your week and your yearly goal."
        case .cover: "Your book's cover, with a + to log."
        case .todaysRings: "Pages, reading days and your streak."
        case .readingGoal: "How far along this year's goal is."
        }
    }

    /// The small square ones sit two to a row.
    var isSmall: Bool {
        switch self {
        case .todaysRings, .readingGoal: true
        case .continueReading, .bookshelf, .bookAndStats, .cover: false
        }
    }
}

/// Pictures of the widgets and how to add one: a step of Make it yours, and the Widgets page in
/// Settings. iOS has no way for an app to add a widget for you, so this says how.
struct WidgetGallery: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            WidgetHowTo().boxed()
            VStack(alignment: .leading, spacing: 18) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) {
                    ForEach(WidgetPicture.allCases.filter { !$0.isSmall }) { WidgetPictureView(widget: $0) }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 18, alignment: .top)], alignment: .leading, spacing: 18) {
                    ForEach(WidgetPicture.allCases.filter(\.isSmall)) { WidgetPictureView(widget: $0) }
                }
            }
            .glassPanel()
            .boxed()
        }
    }
}

private struct WidgetPictureView: View {
    let widget: WidgetPicture

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(widget.image)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(widget.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(widget.detail).font(.footnote).foregroundStyle(Theme.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // A picture is never drawn much bigger than the widget itself.
        .frame(maxWidth: widget.isSmall ? 200 : 400, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// How to add one, in the words iOS uses.
private struct WidgetHowTo: View {
    private static var steps: [String] {
        // iOS 18 put the + of iOS 17 under Edit.
        let edit = if #available(iOS 18.0, *) { "Tap Edit at the top, then Add Widget." } else { "Tap the + at the top." }
        return [
            "Touch and hold an empty spot on your Home Screen until the apps jiggle.",
            edit,
            "Search for Book Worms, swipe to the one you like and tap Add Widget.",
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ChoiceTitle("How to add one")
            ForEach(Array(Self.steps.enumerated()), id: \.offset) { index, step in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text("\(index + 1).").font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                    Text(step).font(.subheadline).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
            }
            Text("To match your theme, touch and hold the widget, tap Edit Widget and set Background to My app theme. Your Lock Screen has room for some too: touch and hold it, then tap Customize.")
                .font(.footnote).foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

/// Settings → Appearance → Widgets.
struct WidgetsPage: View {
    var body: some View {
        ScrollView {
            WidgetGallery()
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
        }
        .ambientBackground()
        .navigationTitle("Widgets")
        .navigationBarTitleDisplayMode(.inline)
        .usageScreen("Widgets")
    }
}
