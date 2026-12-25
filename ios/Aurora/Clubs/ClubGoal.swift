import Foundation
import Supabase
import SwiftUI

// Club reading goals: a club aims at one number for a year, in books or pages, and every
// member's reading adds to it. Mirrors src/domain/club-goals.ts (wording, pace, suggestions)
// and the website's /clubs/[id]/goal and /goal pages.

/// One row of public.club_goal(). `target` is nil when no goal is set for that year.
struct ClubGoalRow: Decodable, Hashable, Identifiable {
    var id: Int { year }
    let year: Int
    /// "books" or "pages".
    let kind: String?
    let target: Int?
    let progress: Int
    let members: Int
    let contributors: Int
    /// What you've added; nil when your reading isn't shared with the club, so you aren't counted.
    let myAmount: Int?
    let completedAt: String?
    let canEdit: Bool
    let leaders: [Leader]

    struct Leader: Decodable, Hashable {
        let userId: UUID
        let amount: Int
        enum CodingKeys: String, CodingKey {
            case userId = "user_id"
            case amount
        }
    }

    enum CodingKeys: String, CodingKey {
        case year, kind, target, progress, members, contributors, leaders
        case myAmount = "my_amount"
        case completedAt = "completed_at"
        case canEdit = "can_edit"
    }

    init(
        year: Int, kind: String? = nil, target: Int? = nil, progress: Int = 0, members: Int = 0, contributors: Int = 0,
        myAmount: Int? = nil, completedAt: String? = nil, canEdit: Bool = false, leaders: [Leader] = []
    ) {
        self.year = year
        self.kind = kind
        self.target = target
        self.progress = progress
        self.members = members
        self.contributors = contributors
        self.myAmount = myAmount
        self.completedAt = completedAt
        self.canEdit = canEdit
        self.leaders = leaders
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        year = Int(Competition.number(c, .year))
        kind = try? c.decodeIfPresent(String.self, forKey: .kind)
        target = (try? c.decodeIfPresent(Double.self, forKey: .target)).map { Int($0) }
        progress = Int(Competition.number(c, .progress))
        members = Int(Competition.number(c, .members))
        contributors = Int(Competition.number(c, .contributors))
        myAmount = (try? c.decodeIfPresent(Double.self, forKey: .myAmount)).map { Int($0) }
        completedAt = try? c.decodeIfPresent(String.self, forKey: .completedAt)
        canEdit = (try? c.decode(Bool.self, forKey: .canEdit)) ?? false
        leaders = (try? c.decodeIfPresent([Leader].self, forKey: .leaders)) ?? []
    }

    /// The goal itself, when one is set.
    var goal: ClubGoal.Goal? {
        guard let kind, let target else { return nil }
        return ClubGoal.Goal(kind: kind, target: target, progress: progress, year: year)
    }
}

/// What a club's goal screen shows (getClubGoalScreen on the website).
struct ClubGoalScreen {
    let row: ClubGoalRow
    /// In December, next year's goal under this year's, for whoever can set it or once it is set.
    let next: ClubGoalRow?

    /// The goal of the year asked for when it has one, else the one the club is about now.
    init?(asked: ClubGoalRow?, now: ClubGoalRow?, next: ClubGoalRow?) {
        guard let row = asked?.goal == nil ? now : asked else { return nil }
        self.row = row
        self.next = next.flatMap { $0.year == row.year + 1 && ($0.goal != nil || $0.canEdit) ? $0 : nil }
    }
}

enum ClubGoal {
    struct Goal: Hashable {
        let kind: String
        let target: Int
        let progress: Int
        let year: Int
        var isPages: Bool { kind == "pages" }
    }

    enum Status: Equatable { case upcoming, done, ahead, onTrack, behind, over }

    static let rules =
        "Every member's reading counts, in any format: books finished that year, or pages read (up to 400 from one book a day, imported history left out). Members who keep their reading to friends or to themselves aren't counted."

    static let limits: [String: ClosedRange<Int>] = ["books": 1 ... 5000, "pages": 100 ... 5_000_000]

    static func unit(_ kind: String, _ count: Int) -> String {
        kind == "books" ? (count == 1 ? "book" : "books") : (count == 1 ? "page" : "pages")
    }

    private static func n(_ value: Int) -> String { Competition.n(value) }

    /// A starting point: a book a month each, or the monthly quest's 300 pages each.
    static func suggestedTarget(_ kind: String, members: Int) -> Int {
        let people = max(1, members)
        if kind == "books" { return max(12, people * 12) }
        return max(1000, Int((Double(people * 3600) / 500).rounded()) * 500)
    }

    /// "60 books together in 2027".
    static func title(_ g: Goal) -> String { "\(n(g.target)) \(unit(g.kind, g.target)) together in \(String(g.year))" }

    /// "18 of 60 books".
    static func progressText(_ g: Goal) -> String { "\(n(g.progress)) of \(n(g.target)) \(unit(g.kind, g.target))" }

    /// "4 books from you".
    static func mine(_ kind: String, _ amount: Int) -> String { "\(n(amount)) \(unit(kind, amount)) from you" }

    /// Next year's goal in one line, under this year's: "2027 goal: 60 books", or when it starts.
    static func ahead(_ row: ClubGoalRow) -> String {
        row.goal.map { "\(String($0.year)) goal: \(n($0.target)) \(unit($0.kind, $0.target))" } ?? "\(String(row.year)) starts January 1"
    }

    /// The year now, in UTC like app.club_goal_year in the database.
    static func currentYear(_ now: Date = Date()) -> Int { utc.component(.year, from: now) }

    /// In December, the year a club can plan ahead for. Nil the rest of the year.
    static func nextYear(_ now: Date = Date()) -> Int? {
        utc.component(.month, from: now) == 12 ? currentYear(now) + 1 : nil
    }

    /// The `?year=` of a goal screen's address, or nil when it isn't a year a goal can have.
    static func year(inAddress address: String) -> Int? {
        URLComponents(string: address)?.queryItems?.first { $0.name == "year" }?.value
            .flatMap { Int($0) }.flatMap { (2000 ... 2100).contains($0) ? $0 : nil }
    }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    static func fraction(_ g: Goal) -> Double { g.target > 0 ? max(0, min(1, Double(g.progress) / Double(g.target))) : 0 }

    static func prompt(year: Int, canEdit: Bool) -> String {
        canEdit
            ? "Pick a number of books or pages for \(String(year)) and everyone's reading adds to it."
            : "Your club hasn't set a \(String(year)) goal yet. The owner or an admin can set one."
    }

    /// How the goal is going on `today` (YYYY-MM-DD in this phone's zone), against an even
    /// pace through the year. Mirrors clubGoalPace on the website.
    static func pace(_ g: Goal, today: String) -> (status: Status, line: String) {
        let year = Int(today.prefix(4)) ?? g.year
        if g.progress >= g.target {
            let over = g.progress - g.target
            return (.done, over > 0 ? "Goal reached, \(n(over)) \(unit(g.kind, over)) over." : "Goal reached!")
        }
        if year < g.year { return (.upcoming, "Starts January 1. Everything members read in \(String(g.year)) counts.") }
        let left = g.target - g.progress
        if year > g.year { return (.over, "The year ended \(n(left)) \(unit(g.kind, left)) short.") }

        let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
        let days = leap ? 366 : 365
        let doy = dayOfYear(today)
        let expected = Double(g.target * doy) / Double(days)
        let raw = Double(g.progress) - expected
        let margin = g.isPages ? max(50, Double(g.target) / 100) : 1
        let monthsLeft = max(0.25, Double(days - doy + 1) / Double(days) * 12)
        let perMonth = Double(left) / monthsLeft
        let perMonthText = g.isPages
            ? n(Int((perMonth / 10).rounded(.up)) * 10)
            : ((perMonth * 10).rounded() / 10).formatted(.number.locale(Locale(identifier: "en_US")))
        if raw >= margin {
            let ahead = g.isPages ? Int(raw.rounded()) : Int(raw.rounded(.down))
            return (.ahead, "\(n(ahead)) \(unit(g.kind, ahead)) ahead of pace")
        }
        if raw <= -margin {
            let behind = g.isPages ? Int((-raw).rounded()) : Int((-raw).rounded(.up))
            if perMonth >= Double(left) {
                let daysLeft = days - doy
                return (.behind, "\(n(left)) to go, \(daysLeft == 0 ? "last day of the year" : "\(daysLeft) \(daysLeft == 1 ? "day" : "days") left").")
            }
            return (.behind, "\(n(behind)) \(unit(g.kind, behind)) behind pace. About \(perMonthText) a month gets you there.")
        }
        return (.onTrack, "Right on track. About \(perMonthText) \(unit(g.kind, 2)) a month keeps it there.")
    }

    private static func dayOfYear(_ day: String) -> Int {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return 1 }
        guard let date = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])) else { return 1 }
        return utc.ordinality(of: .day, in: .year, for: date) ?? 1
    }

    /// Today as YYYY-MM-DD in this phone's zone.
    static func today(_ now: Date = Date()) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: now)
    }
}

extension AuroraAPI {
    /// A club's goal for a year (nil year: the one its goal screen is about, this year or next
    /// year in December when this year has none). Nil when you're not a member.
    func clubGoal(clubId: UUID, year: Int? = nil) async throws -> ClubGoalRow? {
        struct Params: Encodable { let p_club: UUID; let p_year: Int? }
        let rows: [ClubGoalRow] = try await client
            .rpc("club_goal", params: Params(p_club: clubId, p_year: year))
            .execute()
            .value
        return rows.first
    }

    /// What a club's goal screen shows, asked for a year or not. Nil when you're not a member.
    func clubGoalScreen(clubId: UUID, year: Int?) async throws -> ClubGoalScreen? {
        async let now = clubGoal(clubId: clubId)
        async let asked = clubGoalRow(clubId: clubId, in: year)
        async let next = clubGoalRow(clubId: clubId, in: ClubGoal.nextYear())
        return try await ClubGoalScreen(asked: asked, now: now, next: next)
    }

    /// The extra years a goal screen may show: nil without one, or when it can't be read.
    private func clubGoalRow(clubId: UUID, in year: Int?) async -> ClubGoalRow? {
        guard let year else { return nil }
        return (try? await clubGoal(clubId: clubId, year: year)) ?? nil
    }

    /// Set, change or (nil target) take down a club's goal. Owner and admins only.
    func setClubGoal(clubId: UUID, year: Int, kind: String, target: Int?) async throws {
        struct Params: Encodable { let p_club: UUID; let p_year: Int; let p_kind: String; let p_target: Int? }
        do {
            try await client
                .rpc("set_club_goal", params: Params(p_club: clubId, p_year: year, p_kind: kind, p_target: target))
                .execute()
        } catch let error as PostgrestError where error.code == "42501" || error.code == "22023" {
            throw SocialError.message(Competition.sentence(error.message, fallback: "That goal can't be saved."))
        }
    }
}

// MARK: Views

/// The goal as a ring and a few lines: how far, how it's going, what you added.
struct ClubGoalProgressView: View {
    let goal: ClubGoal.Goal
    let myAmount: Int?
    var large = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pace = ClubGoal.pace(goal, today: ClubGoal.today())
        let percent = Percent.whole(ClubGoal.fraction(goal) * 100)
        let ring: CGFloat = large ? 84 : 60
        AnyLayout(typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 16))) {
            GoalRing(fraction: ClubGoal.fraction(goal), text: "\(percent)%", size: ring, lineWidth: large ? 8 : 6,
                     font: large ? .subheadline : .caption)
            VStack(alignment: .leading, spacing: 4) {
                Text(ClubGoal.title(goal)).font(Theme.display(large ? 22 : 17)).foregroundStyle(Theme.ink)
                Text(ClubGoal.progressText(goal)).font(.footnote.monospacedDigit()).foregroundStyle(Theme.inkMuted)
                Text(pace.line)
                    .font(.footnote)
                    .foregroundStyle(pace.status == .done || pace.status == .ahead ? Theme.success : Theme.inkMuted)
                if let myAmount, myAmount > 0 {
                    Text(ClubGoal.mine(goal.kind, myAmount)).font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// On the club page: the goal's progress, or (for the owner and admins) an offer to set one.
/// Nothing for members while no goal is set.
struct ClubGoalCard: View {
    let clubId: UUID
    let row: ClubGoalRow?

    var body: some View {
        if let row, row.goal != nil || row.canEdit {
            NavigationLink(value: ClubRoute.goal(clubId)) {
                VStack(alignment: .leading, spacing: 12) {
                    if let goal = row.goal {
                        ClubGoalProgressView(goal: goal, myAmount: row.myAmount)
                    } else {
                        Text("Set a \(String(row.year)) club goal").font(Theme.display(20)).foregroundStyle(Theme.ink)
                        Text("A number of books or pages to read together. Everyone's reading adds to it.")
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 4) {
                        Text(row.goal == nil ? "Set a goal" : "See the goal")
                        Image(systemName: "chevron.right").imageScale(.small)
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.pageAccent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .glassPanel()
        }
    }
}

/// A club's goal screen: progress, who's adding to it, and the editor for the owner and admins.
struct ClubGoalView: View {
    let api: AuroraAPI
    let clubId: UUID
    /// The year a notification or a link is about; nil for the one the club is about now.
    var year: Int?
    /// Shown inside the /goal chooser when you're in one club: no title or screen name of its own.
    var embedded = false
    @State private var screen: ClubGoalScreen?
    @State private var club: AuroraAPI.ClubDetail?
    @State private var me: UUID?
    @State private var loaded = false
    /// The year whose goal is being set or changed.
    @State private var editing: ClubGoalRow?
    @State private var error: String?

    private var row: ClubGoalRow? { screen?.row }

    var body: some View {
        if embedded {
            content
        } else {
            ScrollView {
                content
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    .frame(maxWidth: 720)
                    .frame(maxWidth: .infinity)
            }
            .ambientBackground()
            .scrollContentBackground(.hidden)
            .navigationTitle(row.map { "\(String($0.year)) club goal" } ?? "Club goal")
            .navigationBarTitleDisplayMode(.inline)
            .floatingNavigationBar()
            .usageScreen("Club goal")
            .refreshable { await load() }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let row {
                VStack(alignment: .leading, spacing: 6) {
                    if let club { ClubNameLink(clubId: clubId, name: club.name) }
                    Text("\(String(row.year)) club goal").font(Theme.display(30)).foregroundStyle(Theme.ink)
                    if row.goal == nil {
                        Text(ClubGoal.prompt(year: row.year, canEdit: row.canEdit)).foregroundStyle(Theme.inkMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.top, 4)
                goalCard(row)
                if let goal = row.goal { leadersCard(row, goal: goal) }
                Text(ClubGoal.rules).font(.footnote).foregroundStyle(Theme.inkFaint)
                    .fixedSize(horizontal: false, vertical: true)
            } else if loaded {
                ContentUnavailableView("Goal not found", systemImage: "target", description: Text("You may have left this club.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .task { await load() }
        .sheet(item: $editing) { row in
            ClubGoalEditor(api: api, clubId: clubId, year: row.year, members: club?.members.count ?? max(1, row.members), current: row.goal) {
                await load()
            }
        }
        .errorAlert($error)
    }

    private func goalCard(_ row: ClubGoalRow) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let goal = row.goal {
                ClubGoalProgressView(goal: goal, myAmount: row.myAmount, large: true)
            } else if !row.canEdit {
                EmptyNote("No goal yet", detail: "Ask your club's owner or an admin to set one. Your reading will count from January 1.")
            }
            // A year that is over can be looked at, not changed (set_club_goal).
            if row.canEdit, row.year >= ClubGoal.currentYear() {
                Button(row.goal == nil ? "Set the goal" : "Change the goal") { editing = row }
                    .buttonStyle(PillButtonStyle(kind: row.goal == nil ? .primary : .secondary))
            }
            if let next = screen?.next { nextYear(next) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    /// Next year's goal under this year's, the same line your own goal has.
    @ViewBuilder
    private func nextYear(_ next: ClubGoalRow) -> some View {
        Divider().overlay(Theme.line)
        SectionHeaderRow {
            Text(ClubGoal.ahead(next)).font(.footnote).foregroundStyle(Theme.inkMuted)
        } trailing: {
            if next.canEdit {
                PanelButton(next.goal == nil ? "Set a \(String(next.year)) goal" : "Change") { editing = next }
                    .accessibilityLabel(next.goal == nil ? "Set a \(String(next.year)) goal" : "Change the \(String(next.year)) goal")
            }
        }
    }

    private func leadersCard(_ row: ClubGoalRow, goal: ClubGoal.Goal) -> some View {
        let top = max(1, row.leaders.first?.amount ?? 1)
        return SectionCard(title: "Who's adding to it", subtitle: "\(row.contributors) of \(row.members) \(row.members == 1 ? "member" : "members")") {
            if row.leaders.isEmpty {
                Text(row.progress > 0 ? "Members you can see haven't added to it yet." : "Nobody has added to it yet. Log some reading and you'll be first.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(row.leaders, id: \.userId) { leader in
                        let member = club?.members.first { $0.userId == leader.userId }
                        let name = leader.userId == me ? "You" : (member?.name ?? "Member")
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 10) {
                                PersonLink(username: member?.profile?.username, reach: 8) {
                                    HStack(spacing: 10) {
                                        SmallAvatar(url: member?.profile?.avatarUrl, name: member?.name ?? name, size: 28)
                                        Text(name).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 8)
                                Text("\(Competition.n(leader.amount)) \(ClubGoal.unit(goal.kind, leader.amount))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.inkMuted)
                            }
                            AuroraProgressBar(fraction: Double(leader.amount) / Double(top), height: 6)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    private func load() async {
        async let goalTask = api.clubGoalScreen(clubId: clubId, year: year)
        async let clubTask = api.club(clubId)
        async let meTask = api.currentUserId()
        do {
            screen = try await goalTask
        } catch {
            self.error = ErrorText.reason(error)
        }
        club = (try? await clubTask) ?? nil
        me = try? await meTask
        loaded = true
    }
}

/// Set or change a club's goal: books or pages, and how many.
struct ClubGoalEditor: View {
    let api: AuroraAPI
    let clubId: UUID
    let year: Int
    let members: Int
    let current: ClubGoal.Goal?
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind: String
    @State private var target: Int
    @State private var isSaving = false
    @State private var error: FormError?

    init(api: AuroraAPI, clubId: UUID, year: Int, members: Int, current: ClubGoal.Goal?, onSaved: @escaping () async -> Void) {
        self.api = api
        self.clubId = clubId
        self.year = year
        self.members = members
        self.current = current
        self.onSaved = onSaved
        let kind = current?.kind ?? "books"
        _kind = State(initialValue: kind)
        _target = State(initialValue: current?.target ?? ClubGoal.suggestedTarget(kind, members: members))
    }

    private var range: ClosedRange<Int> { ClubGoal.limits[kind] ?? 1 ... 5000 }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Count", selection: $kind) {
                        Text("Books finished").tag("books")
                        Text("Pages read").tag("pages")
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: kind) { _, next in
                        target = current?.kind == next ? (current?.target ?? 0) : ClubGoal.suggestedTarget(next, members: members)
                    }
                    NumberStepper(
                        title: kind == "pages" ? "Pages in \(String(year))" : "Books in \(String(year))",
                        value: $target, range: range, step: kind == "pages" ? 500 : 1,
                        label: kind == "pages" ? "Pages to read together" : "Books to read together"
                    )
                } footer: {
                    Text(kind == "books"
                        ? "About a book a month each is \(Competition.n(ClubGoal.suggestedTarget("books", members: members))) for \(members) \(members == 1 ? "member" : "members")."
                        : "About 300 pages a month each is \(Competition.n(ClubGoal.suggestedTarget("pages", members: members))) for \(members) \(members == 1 ? "member" : "members").")
                }
                if current != nil {
                    Section {
                        DestructiveButton("Remove the goal") { save(nil) }
                    }
                }
                FormErrorSection(error)
            }
            .themedForm()
            .showsFormError(error)
            .navigationTitle("\(String(year)) club goal")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save") { save(target) }.disabled(isSaving || !range.contains(target))
                }
            }
        }
        .sheetClose("Cancel")
        .presentationDetents([.medium, .large])
    }

    private func save(_ value: Int?) {
        isSaving = true
        Task {
            do {
                try await api.setClubGoal(clubId: clubId, year: year, kind: kind, target: value)
                await onSaved()
                dismiss()
            } catch {
                self.error = FormError(ErrorText.reason(error))
            }
            isSaving = false
        }
    }
}

/// bookworms.live/goal (the App Store event's link): your club's goal when you're in one club,
/// a list when you're in several, and when you're in none, your own goal beside starting or joining a club.
struct ClubGoalsView: View {
    let api: AuroraAPI
    /// Back to the Clubs list, where you start or join a club.
    @Environment(\.dismiss) private var dismiss
    @State private var clubs: [ClubWithGoal] = []
    @State private var loaded = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
                } else if clubs.count == 1, let only = clubs.first {
                    ClubGoalView(api: api, clubId: only.id, embedded: true)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Overline(clubs.isEmpty ? "Reading goal" : "Club goal")
                        Text(clubs.isEmpty ? "How much will you read in \(String(year))?" : "Read \(String(year)) together")
                            .font(Theme.display(30)).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                        if !clubs.isEmpty {
                            Text("Pick a club to see its goal.").foregroundStyle(Theme.inkMuted)
                        }
                    }
                    .padding(.top, 4)
                    if clubs.isEmpty {
                        choice("Your goal", "Pick a number of books, pages or hours. Every format counts.") {
                            NavigationLink("Set my goal", value: ReadingRoute.goals).buttonStyle(.pill)
                        }
                        choice("A club goal", "What members read adds up to one number. Start a club or join one, then set it from the club page.") {
                            Button("Start or join a club") { dismiss() }.buttonStyle(.pillSecondary)
                        }
                    } else {
                        ForEach(clubs) { club in
                            NavigationLink(value: ClubRoute.goal(club.id)) { ClubGoalSummary(club: club).glassPanel() }
                                .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle(loaded && clubs.isEmpty ? "Reading goal" : "Club goal")
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .usageScreen("Club goal")
        .task { await load() }
        .refreshable { await load() }
    }

    /// One way to set a goal, for a reader who is in no club yet.
    private func choice(_ title: String, _ detail: String, @ViewBuilder action: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title).font(Theme.display(20)).foregroundStyle(Theme.ink)
            Text(detail)
                .font(.subheadline)
                .foregroundStyle(Theme.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
            action()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var year: Int {
        clubs.lazy.compactMap(\.row).first?.year ?? ClubGoal.nextYear() ?? ClubGoal.currentYear()
    }

    private func load() async {
        clubs = (try? await api.clubGoals()) ?? []
        loaded = true
    }
}

/// One of your clubs and its goal, for a list of them.
struct ClubWithGoal: Identifiable {
    let id: UUID
    let name: String
    /// Nil when it couldn't be read.
    let row: ClubGoalRow?
}

extension AuroraAPI {
    /// Each of your clubs with its goal, in your clubs' order.
    func clubGoals() async throws -> [ClubWithGoal] {
        let clubs = try await myClubs()
        return await withTaskGroup(of: (Int, ClubWithGoal).self) { group in
            for (index, club) in clubs.enumerated() {
                group.addTask { (index, ClubWithGoal(id: club.id, name: club.name, row: (try? await self.clubGoal(clubId: club.id)) ?? nil)) }
            }
            return await group.reduce(into: []) { $0.append($1) }.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }
}

/// One club in a list of clubs: its name, and its goal with a bar, or that it has none yet.
struct ClubGoalSummary: View {
    let club: ClubWithGoal

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(club.name).font(Theme.display(17)).foregroundStyle(Theme.ink)
            if let goal = club.row?.goal {
                Text(ClubGoal.title(goal)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                AuroraProgressBar(fraction: ClubGoal.fraction(goal), height: 6)
                Text(ClubGoal.progressText(goal)).font(.caption.monospacedDigit()).foregroundStyle(Theme.inkFaint)
            } else {
                Text(club.row?.canEdit == true ? "No goal yet. Set one." : "No goal yet").font(.subheadline).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
