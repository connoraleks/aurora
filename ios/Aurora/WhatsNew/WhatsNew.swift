import SwiftUI

/// "What's new": the big features of each update. The list lives on the website
/// (src/domain/whats-new.ts, served at /api/v1/whats-new), so its words can change without an
/// App Store update. Shown once after an update, like Apple's own apps; Settings and the
/// Account sheet reopen it.
struct WhatsNewRelease: Decodable, Identifiable, Hashable {
    let id: String
    let liveAt: Date
    let items: [WhatsNewItem]

    var label: String { liveAt.formatted(.dateTime.month(.wide).day().year()) }

    /// One day's updates under one date. Several can go live on the same day, and the list
    /// shows each date once (as the website does), newest first.
    struct Day: Identifiable, Hashable {
        let id: String
        let label: String
        var items: [WhatsNewItem]
    }

    static func byDay(_ releases: [WhatsNewRelease]) -> [Day] {
        var days: [Day] = []
        for release in releases {
            if let last = days.indices.last, days[last].label == release.label {
                days[last].items += release.items
            } else {
                days.append(Day(id: release.id, label: release.label, items: release.items))
            }
        }
        return days
    }
}

struct WhatsNewItem: Decodable, Hashable {
    struct Action: Decodable, Hashable {
        let label: String
        /// "discover", "import", "find-book", … (WHATS_NEW_TARGETS on the website).
        let to: String
    }

    let title: String
    let how: String
    let icon: String
    let action: Action?
    /// Listed first when the sheet has more highlights than it shows at once (`popupOrder`).
    var headline: Bool?
    /// Fills the sheet by itself first, with the rest behind a button (`WhatsNew.popupLead`).
    var lead: Bool?

    var symbol: String {
        switch icon {
        case "sparkles": "sparkles"
        case "download": "square.and.arrow.down"
        case "check": "checkmark.circle"
        case "people": "person.3"
        case "list": "list.bullet"
        case "bolt": "bolt"
        case "book": "book"
        case "chart": "chart.bar"
        case "search": "magnifyingglass"
        default: "star"
        }
    }

    /// Where the button goes in the app; nil hides the button (a target this build can't open).
    var route: DeepLinks.Route? {
        switch action?.to {
        case "home": .home
        case "library": .shelf
        case "discover": .discover
        case "import": .importBooks
        case "find-book": .findBook
        case "search": .search("")
        case "clubs": .clubs
        case "friends": .friends
        case "messages": .messages
        case "league": .league
        case "stats": .stats
        case "goals": .goals
        case "settings": .settings
        case "make-it-yours": .makeItYours
        default: nil
        }
    }
}

/// What the sheet shows after an update: the highlights of every release new to this phone,
/// newest first (the big ones first when there are many), under the date of the newest.
struct WhatsNewUpdate: Identifiable, Hashable {
    let newest: WhatsNewRelease
    /// What the sheet opens on by itself, if one of them is a lead.
    let lead: WhatsNewItem?
    let items: [WhatsNewItem]

    var id: String { newest.id }

    /// Nil when nothing is new.
    init?(_ releases: [WhatsNewRelease]) {
        guard let newest = releases.first else { return nil }
        self.newest = newest
        // A highlight is told once, even if two releases carry the same words.
        var seen = Set<WhatsNewItem>()
        let told = WhatsNew.popupLead(releases.flatMap(\.items).filter { seen.insert($0).inserted })
        lead = told.lead
        items = WhatsNew.popupOrder(told.rest)
    }
}

enum WhatsNew {
    static let seenKey = "whatsNew.seen"
    /// Matches WHATS_NEW_SHOW_DAYS on the website.
    static let showDays: Double = 45

    /// When this build's code was taken from main (set by ios/scripts/release-testflight.sh).
    /// Xcode builds of your own checkout have everything, so they count as now.
    static var builtAt: Date {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "AuroraSourceDate") as? String,
           let seconds = TimeInterval(raw) {
            return Date(timeIntervalSince1970: seconds)
        }
        return .now
    }

    /// Matches WHATS_NEW_POPUP_ITEMS on the website: how many highlights the sheet lists before
    /// "Show N more".
    static let popupItems = 6

    /// How many of `total` highlights the sheet lists at first (popupFirst on the website). One
    /// or two more than the usual number are simply shown.
    static func popupFirst(_ total: Int) -> Int {
        total <= popupItems + 2 ? total : popupItems
    }

    /// The order the sheet lists its highlights in (popupOrder on the website): as they come when
    /// they all show, and the headlines first when most wait behind "Show N more".
    static func popupOrder(_ items: [WhatsNewItem]) -> [WhatsNewItem] {
        guard popupFirst(items.count) < items.count else { return items }
        return items.filter { $0.headline == true } + items.filter { $0.headline != true }
    }

    /// What the sheet opens on by itself, and the highlights behind "See what else is new"
    /// (popupLead on the website). No lead among them: the list, as usual.
    static func popupLead(_ items: [WhatsNewItem]) -> (lead: WhatsNewItem?, rest: [WhatsNewItem]) {
        guard let at = items.firstIndex(where: { $0.lead == true }) else { return (nil, items) }
        var rest = items
        let lead = rest.remove(at: at)
        return (lead, rest)
    }

    /// Same rule as releasesToShow on the website: every release this build has, newer than the
    /// one last seen on this phone, from after the person joined, and not stale, newest first.
    /// All of them, not only the newest: going from one App Store version to the next skips
    /// many releases at once.
    static func releasesToShow(_ releases: [WhatsNewRelease], seenId: String?, joinedAt: Date?, builtAt: Date, now: Date = .now) -> [WhatsNewRelease] {
        let limit = min(now, builtAt)
        let cutoff = now.addingTimeInterval(-showDays * 86_400)
        return releases
            .filter { release in
                if release.liveAt > limit { return false }
                if let seenId, release.id <= seenId { return false }
                if release.liveAt < cutoff { return false }
                if let joinedAt, release.liveAt <= joinedAt { return false }
                return true
            }
            .sorted { $0.id > $1.id }
    }

    static func markSeen(_ release: WhatsNewRelease) {
        let current = UserDefaults.standard.string(forKey: seenKey) ?? ""
        if release.id > current { UserDefaults.standard.set(release.id, forKey: seenKey) }
    }
}

extension AuroraAPI {
    struct WhatsNewResponse: Decodable {
        let releases: [WhatsNewRelease]
        let joinedAt: Date?
    }

    func whatsNew() async throws -> WhatsNewResponse {
        let data = try await webRequest("api/v1/whats-new", query: [URLQueryItem(name: "platform", value: "ios")])
        let decoder = JSONDecoder()
        // The website sends ISO 8601, with or without milliseconds.
        decoder.dateDecodingStrategy = .custom { decoder in
            let raw = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(raw) { return date }
            if let date = try? Date.ISO8601FormatStyle().parse(raw) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(raw)"))
        }
        return try decoder.decode(WhatsNewResponse.self, from: data)
    }
}

/// One release's features: icon, name, how-to and a button to the feature.
struct WhatsNewItemsList: View {
    let items: [WhatsNewItem]
    let onAction: (DeepLinks.Route) -> Void

    var body: some View {
        VStack(spacing: 0) {
            ForEach(items, id: \.self) { item in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: item.symbol)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 40, height: 40)
                        .background(Theme.accentSoft, in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(item.title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                        Text(item.how).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                        if let action = item.action, let route = item.route {
                            Button("\(action.label) ›") { onAction(route) }
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .buttonStyle(.plain)
                                .padding(.top, 3)
                                .frame(minHeight: 32)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) {
                    if item != items.last { Rectangle().fill(Theme.line).frame(height: 1) }
                }
            }
        }
    }
}

/// The sheet shown once after an update. The first few highlights are listed and "Show N more"
/// opens the rest, as on the website. An update with a lead (the personalization update) opens on
/// that one item, and "See what else is new" turns to the list.
struct WhatsNewSheet: View {
    let update: WhatsNewUpdate
    let onAction: (DeepLinks.Route) -> Void
    @State private var showsAll = false
    /// Past the lead, on the list.
    @State private var listed = false
    @Environment(\.dismiss) private var dismiss
    @AccessibilityFocusState private var titleFocused: Bool

    private var first: Int { WhatsNew.popupFirst(update.items.count) }
    private var shown: [WhatsNewItem] { showsAll ? update.items : Array(update.items.prefix(first)) }

    var body: some View {
        Group {
            // A lead this version can't open (a newer list) is left out: its button is the point.
            if let lead = update.lead, let action = lead.action, let route = lead.route, !listed {
                WhatsNewLead(item: lead, date: update.newest.label, action: action.label, hasMore: !update.items.isEmpty) {
                    onAction(route)
                    dismiss()
                } more: {
                    Motion.run { listed = true }
                    Task {
                        try? await Task.sleep(for: .milliseconds(100))
                        titleFocused = true
                    }
                }
            } else {
                list
            }
        }
        .ambientBackground()
        .presentationDragIndicator(.visible)
        .usageScreen("What's new")
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text("UPDATED \(update.newest.label.uppercased())")
                        .font(.caption.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    Text("What's new").font(Theme.display(34)).foregroundStyle(Theme.ink)
                        .accessibilityFocused($titleFocused)
                    Text("A few things worth trying in this update.")
                        .font(.subheadline).foregroundStyle(Theme.inkMuted)
                        .padding(.bottom, 8)
                    WhatsNewItemsList(items: shown) { route in
                        onAction(route)
                        dismiss()
                    }
                    if !showsAll, first < update.items.count {
                        Button("Show \(update.items.count - first) more") {
                            Motion.run { showsAll = true }
                        }
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                        .buttonStyle(.plain)
                        .frame(maxWidth: .infinity, minHeight: 44)
                    }
                }
                .padding(.horizontal, 22)
                .padding(.top, 28)
            }
            Button("Continue") { dismiss() }
                .buttonStyle(.pillWide)
                .padding(.horizontal, 22)
                .padding(.vertical, 16)
        }
    }
}

/// One item with the whole sheet to itself: its words, a picture of what it's about, its button,
/// and the way to the rest.
private struct WhatsNewLead: View {
    let item: WhatsNewItem
    let date: String
    let action: String
    let hasMore: Bool
    let go: () -> Void
    let more: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 6) {
                    Text("UPDATED \(date.uppercased())")
                        .font(.caption.weight(.medium)).foregroundStyle(Theme.inkMuted)
                    // Any larger and "personalization" breaks in two on a phone.
                    Text(item.title).font(Theme.display(34, design: AppThemeStore.shared.headingDesign, upTo: .extraExtraExtraLarge)).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    Text(item.how).font(.body).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    PersonalizationArt().padding(.top, 18)
                }
                .readableColumn()
                .padding(.horizontal, 22)
                .padding(.top, 28)
                .padding(.bottom, 12)
            }
            VStack(spacing: 10) {
                Button(action, action: go).buttonStyle(.pillWide)
                // The largest text sizes need the room for the words above and the buttons.
                if !typeSize.isAccessibilitySize {
                    Text("A few quick picks. Each one saves as you choose it.")
                        .font(.footnote).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center)
                }
                Button(hasMore ? "See what else is new" : "Not now") { if hasMore { more() } else { dismiss() } }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.ink)
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .readableColumn()
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
    }
}

/// A few of the things there are to pick: themes, icons and widgets. Short enough that the
/// headline and the button both show on a folded iPhone Duo.
private struct PersonalizationArt: View {
    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 8) {
                ForEach(AppTheme.presets.dropFirst(2).prefix(3)) { preset in
                    ThemeSwatch(backdrop: preset.backdrop.gradient, accent: preset.accent.color, height: 44)
                }
                ForEach([AppIconChoice.shelf, .winterShelf, .bookplate]) { icon in
                    Image(icon.previewName).resizable().aspectRatio(1, contentMode: .fit)
                        .frame(height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .glassPanel(cornerRadius: 20, padding: 12)
            Image(WidgetPicture.bookshelf.image).resizable().aspectRatio(contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                .frame(maxWidth: 400)
        }
        .accessibilityHidden(true)
    }
}

/// Every update's highlights, newest first (Settings and the Account sheet).
struct WhatsNewListView: View {
    /// Opened from Settings: "Open Settings" goes back to it instead of closing and reopening it.
    var inSettings = false
    /// From Settings: opens Make it yours over it, which stays open underneath.
    var makeItYours: (() -> Void)?
    @Environment(\.auroraAPI) private var api
    @Environment(DeepLinks.self) private var links
    @Environment(\.dismiss) private var dismiss
    @State private var releases: [WhatsNewRelease]?
    @State private var failed = false

    var body: some View {
        List {
            if let releases {
                ForEach(WhatsNewRelease.byDay(releases)) { day in
                    Section(day.label) {
                        WhatsNewItemsList(items: day.items) { route in
                            if inSettings, route == .settings { dismiss() }
                            else if route == .makeItYours, let makeItYours { makeItYours() }
                            else { links.pending = route }
                        }
                            .onPage()
                            .listRowBackground(Color.clear)
                    }
                }
            } else if failed {
                Text("Couldn't load what's new. Check your connection and try again.").foregroundStyle(Theme.inkMuted).themedRows()
            } else {
                ProgressView().frame(maxWidth: .infinity).themedRows()
            }
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("What's new")
        .usageScreen("What's new")
        .task {
            guard releases == nil, let api else { return }
            do {
                let all = try await api.whatsNew().releases
                releases = all.filter { $0.liveAt <= min(.now, WhatsNew.builtAt) }
                if let newest = releases?.first { WhatsNew.markSeen(newest) }
            } catch {
                failed = true
            }
        }
    }
}

private struct WhatsNewPresenter: ViewModifier {
    let api: AuroraAPI
    @Environment(DeepLinks.self) private var links
    @State private var update: WhatsNewUpdate?
    @State private var chosen: DeepLinks.Route?
    @State private var checked = false

    func body(content: Content) -> some View {
        content
            .task {
                guard !checked else { return }
                checked = true
                // Let the first screen settle before sliding a sheet over it.
                try? await Task.sleep(for: .seconds(1))
                guard let response = try? await api.whatsNew() else { return }
                update = WhatsNewUpdate(WhatsNew.releasesToShow(
                    response.releases,
                    seenId: UserDefaults.standard.string(forKey: WhatsNew.seenKey),
                    joinedAt: response.joinedAt,
                    builtAt: WhatsNew.builtAt
                ))
            }
            .sheet(item: $update, onDismiss: {
                // Go to the feature once the sheet is gone, so its own sheets can open.
                if let chosen { links.pending = chosen }
                chosen = nil
            }) { update in
                WhatsNewSheet(update: update) { chosen = $0 }
                    .onAppear { WhatsNew.markSeen(update.newest) }
            }
    }
}

extension View {
    /// Shows "What's new" once after an update that has new features.
    func whatsNewOnUpdate(api: AuroraAPI) -> some View {
        modifier(WhatsNewPresenter(api: api))
    }
}
