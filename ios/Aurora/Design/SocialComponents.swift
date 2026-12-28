import SwiftUI

/// A glass card with a serif title and an optional trailing control, like the website's Card.
struct SectionCard<Trailing: View, Content: View>: View {
    let title: String
    var subtitle: String?
    /// Over the title, the card's whole width: the steps of a vote.
    var above: AnyView?
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            above
            VStack(alignment: .leading, spacing: 2) {
                // At accessibility sizes the header action goes under the title ("Choose a book"
                // was squeezed beside it and broke mid-word).
                SectionHeaderRow {
                    Text(title).font(Theme.display(22)).foregroundStyle(Theme.ink)
                        // A one-word title shrinks to fit rather than breaking ("Leaderboa/rd").
                        .lineLimit(title.contains(" ") ? nil : 1)
                        .minimumScaleFactor(title.contains(" ") ? 1 : 0.6)
                        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                } trailing: {
                    trailing()
                }
                // Under the row, not in it: a long one would push the action under the title.
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(Theme.inkFaint) }
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }
}

extension SectionCard where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, above: AnyView? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, subtitle: subtitle, above: above, trailing: { EmptyView() }, content: content)
    }
}

/// A small text action in the accent colour, for card headers.
struct CardAction: View {
    let title: String
    var action: () -> Void

    init(_ title: String, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title, action: action)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.pageAccent)
    }
}

/// A compact pill button for rows ("Accept", "Add", "Going").
struct SmallPillStyle: ButtonStyle {
    var selected = false
    var destructive = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .modifier(SmallPillLook(selected: selected, destructive: destructive))
            .opacity(configuration.isPressed ? 0.8 : (isEnabled ? 1 : Theme.fadedOpacity(scheme)))
    }
}

/// The small pill's look, for something that opens a menu instead of being a Button (a
/// button style doesn't reach a Menu's label).
struct SmallPillLook: ViewModifier {
    var selected = false
    var destructive = false

    func body(content: Content) -> some View {
        content
            .font(.footnote.weight(.semibold))
            .lineLimit(1)
            // Small pills sit in rows; past the second accessibility size one pill ("Discussion
            // 2 new") was wider than the screen.
            .dynamicTypeSize(...DynamicTypeSize.accessibility2)
            // One still too wide shrinks a little before it is cut short. Only for width: a
            // two-column layout measuring a tight height shrank Home's invite buttons to 8 points
            // on the unfolded Duo.
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .foregroundStyle(selected ? AnyShapeStyle(.pagePrimaryInk) : AnyShapeStyle(destructive ? Theme.danger : Theme.ink))
            .background(Capsule().fill(selected ? AnyShapeStyle(.pagePrimary) : AnyShapeStyle(Theme.surface)))
            .overlay { if !selected { Capsule().stroke(Theme.line) } }
            .modifier(OnCardWhen(filled: !selected))
            // Looks the same size, but taps land up to 7pt above and below (about 44pt in all).
            .padding(.vertical, 7)
            .contentShape(Rectangle())
            .padding(.vertical, -7)
    }
}

extension ButtonStyle where Self == SmallPillStyle {
    static var smallPill: SmallPillStyle { SmallPillStyle() }
    static func smallPill(selected: Bool = false, destructive: Bool = false) -> SmallPillStyle {
        SmallPillStyle(selected: selected, destructive: destructive)
    }
}

/// A tinted tag: role badges, spoiler levels.
struct TagBadge: View {
    let text: String
    var accent = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(accent ? Theme.accent : Theme.inkMuted)
            .background(Capsule().fill(accent ? Theme.accentSoft : Theme.surfaceSunken))
            // A label, not reading text: stops growing at the first accessibility size.
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// A person with photo, name and @handle; taps open their profile.
struct PersonRowView<Actions: View>: View {
    let person: Person
    /// Shows the green "reading now" ring.
    var reading: Bool = false
    /// Shown in place of the @username: why they're here ("Friend request", "In Night Owls").
    var note: String? = nil
    @ViewBuilder var actions: () -> Actions
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes, or when the name and the actions don't fit on one line (a
        // folded Duo, a long name), the actions go under the name, which then gets the full
        // width instead of being cut to "John…".
        if typeSize.isAccessibilitySize {
            stacked(ax: true)
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    identity(fixed: true)
                    actions()
                }
                .padding(.vertical, 8)
                stacked(ax: false)
            }
        }
    }

    private func stacked(ax: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            identity(fixed: false, ax: ax)
            // Under the name, where a book row's buttons sit, not under the photo. At the
            // largest text sizes they keep the whole width.
            HStack(spacing: 8) { actions() }
                .padding(.leading, ax ? 0 : (reading ? 32 : 38) + 12)
        }
        .padding(.vertical, 8)
    }

    private func identity(fixed: Bool, ax: Bool = false) -> some View {
        NavigationLink(value: PersonRoute(username: person.username)) {
            HStack(spacing: 12) {
                PresenceAvatar(person: person, reading: reading, size: reading ? 32 : 38)
                VStack(alignment: .leading, spacing: 1) {
                    Text(person.displayName).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(ax ? 3 : 1)
                        .fixedSize(horizontal: fixed, vertical: false)
                    Text(note ?? "@\(person.username)").font(.caption).foregroundStyle(note != nil ? Theme.inkMuted : Theme.inkFaint)
                        .lineLimit(ax ? 3 : note != nil ? 2 : 1)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: fixed, vertical: false)
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

extension PersonRowView where Actions == EmptyView {
    init(person: Person, reading: Bool = false, note: String? = nil) {
        self.init(person: person, reading: reading, note: note, actions: { EmptyView() })
    }
}

/// Navigation value for a profile, so any screen can push one.
struct PersonRoute: Hashable, Codable {
    /// Where on the profile to land.
    enum Section: String, Hashable, Codable { case achievements, guestbook }

    let username: String
    var section: Section? = nil
}

/// Navigation value for Discover narrowed to one genre (a genre chip on a book's page).
struct GenreRoute: Hashable, Codable {
    /// src/domain/genres.ts.
    let slug: String
}

/// Navigation values for club screens.
enum ClubRoute: Hashable, Codable {
    case club(UUID)
    /// The club's page with Invite people open.
    case invite(UUID)
    case discussion(clubId: UUID, clubBookId: UUID)
    case meetings(UUID)
    case meeting(clubId: UUID, meetingId: UUID)
    case vote(UUID)
    case polls(UUID)
    case wishlists(UUID)
    /// The club's books in one place: what it's reading, and free ones anyone in it can open.
    case library(UUID)
    case reports(UUID)
    /// The club's books: reading now with where everyone is, up next, finished.
    case books(UUID)
    /// The club's people: titles, leaderboard, members, invites.
    case people(UUID)
    /// A club's yearly reading goal, the one it is about now or the year named (by a notification).
    case goal(UUID, year: Int? = nil)
    /// bookworms.live/goal: your club's goal, or a list of your clubs' goals.
    case goals

    /// The screens to open for a link from outside the app: the club, then the screen, so Back
    /// goes to that club rather than to the list of clubs.
    var withClubBehind: [ClubRoute] {
        switch self {
        case .club, .invite, .goals: [self]
        case .discussion(let id, _), .meetings(let id), .meeting(let id, _), .vote(let id), .polls(let id),
             .wishlists(let id), .library(let id), .reports(let id), .books(let id), .people(let id), .goal(let id, _): [.club(id), self]
        }
    }
}

/// A soft line of explanatory text for empty sections.
struct EmptyNote: View {
    let title: String
    var detail: String?

    init(_ title: String, detail: String? = nil) {
        self.title = title
        self.detail = detail
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            if let detail { Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }
}

/// Thin dividers between rows in a card.
struct RowDivider: View {
    var body: some View { Divider().overlay(Theme.line) }
}

/// Report a person, comment, meeting, message or club. Comment and meeting reports go to the
/// club's admins, as do messages in its chat; the rest to Aurora's moderators.
struct ReportSheet: View {
    let api: AuroraAPI
    let subject: ReportSubject
    let subjectId: UUID
    var title = "Report"
    /// Who will see what, where a report takes more along than the thing itself.
    var note: String?
    @Environment(\.dismiss) private var dismiss
    @State private var reason: ReportReason?
    @State private var details = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if sent {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Reported. Thanks.").font(Theme.display(24)).foregroundStyle(Theme.ink)
                            Text("We'll take a look. You can also block someone from their profile.").foregroundStyle(Theme.inkMuted)
                        }
                    } else {
                        Text("What's wrong?").font(Theme.display(24)).foregroundStyle(Theme.ink)
                        if let note { Text(note).font(.subheadline).foregroundStyle(Theme.inkMuted) }
                        VStack(spacing: 0) {
                            ForEach(ReportReason.allCases) { r in
                                Button { reason = r } label: {
                                    HStack {
                                        Text(r.label).foregroundStyle(Theme.ink)
                                        Spacer()
                                        Image(systemName: reason == r ? "largecircle.fill.circle" : "circle")
                                            .foregroundStyle(reason == r ? Theme.accent : Theme.inkFaint)
                                    }
                                    .padding(.vertical, 12)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                if r != ReportReason.allCases.last { RowDivider() }
                            }
                        }
                        .glassPanel(padding: 16)
                        TextField("Anything else we should know? (optional)", text: $details, axis: .vertical)
                            .lineLimit(3 ... 6)
                            .glassField()
                        if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
                        Button(sending ? "Sending…" : "Send report") { send() }
                            .buttonStyle(.pillWide)
                            .disabled(reason == nil || sending)
                    }
                }
                .padding(20)
            }
            .ambientBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
        }
        .sheetClose(sent ? "Done" : "Cancel", unsaved: !sent && TypedText.changed(details))
        .presentationDetents([.large])
    }

    private func send() {
        guard let reason else { return }
        sending = true
        error = nil
        Task {
            do {
                try await api.report(subject, id: subjectId, reason: reason, details: details)
                sent = true
            } catch {
                self.error = "Couldn't send the report. Try again."
            }
            sending = false
        }
    }
}

/// Runs an action, showing a failure as an alert-friendly message.
@MainActor
func perform(_ message: Binding<String?>, _ work: @escaping () async throws -> Void) async {
    _ = await performed(message, work)
}

/// `perform` that also says whether the work went through, for a tap that is shown before the
/// server answers and has to be taken back when it fails. Once it's saved, anything it earned is
/// stamped on screen (AchievementCenter), so a new button needs nothing for that.
@MainActor
func performed(_ message: Binding<String?>, _ work: @escaping () async throws -> Void) async -> Bool {
    do {
        try await work()
        AchievementCenter.shared.somethingSaved()
        return true
    } catch {
        message.wrappedValue = ErrorText.reason(error, unknown: "Something went wrong. Try again.")
        return false
    }
}

extension View {
    /// Shows `message` as an alert and clears it when dismissed.
    func errorAlert(_ message: Binding<String?>) -> some View {
        modifier(ErrorAlert(message: message))
    }
}

/// The message's first sentence is the alert's title ("Couldn't save the goal") and the rest
/// the line under it: under a fixed "Couldn't do that" most alerts said "Couldn't" twice.
private struct ErrorAlert: ViewModifier {
    @Binding var message: String?
    /// What the alert last said, so its words stay put while it closes (the message is nil by then).
    @State private var last = ErrorText.alert("")

    func body(content: Content) -> some View {
        let text = message.map { ErrorText.alert($0) } ?? last
        content
            .alert(text.title, isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(text.message)
            }
            .onChange(of: message) { _, new in
                guard let new else { return }
                last = ErrorText.alert(new)
                // Counts that an error was shown, and on which screen. Never the message.
                UsageStats.errorShown()
            }
    }
}

// MARK: - Reading now and cheers

/// A photo with the green "reading now" ring around it.
struct PresenceAvatar: View {
    let person: Person
    var reading: Bool
    var size: CGFloat = 38

    var body: some View {
        AvatarImage(url: person.avatarUrl, name: person.displayName)
            .frame(width: size, height: size)
            .font(.system(size: size * 0.4))
            .padding(reading ? 3 : 0)
            .overlay {
                if reading {
                    Circle().strokeBorder(Theme.success, lineWidth: 2.5)
                }
            }
            .accessibilityLabel(reading ? "\(person.displayName), reading now" : person.displayName)
    }
}

/// "Reading now": friends with a book open, as a horizontal row of ringed photos.
struct ReadingNowStrip: View {
    let rows: [ReadingNow]

    var body: some View {
        if !rows.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle().fill(Theme.success).frame(width: 7, height: 7)
                    Text("READING NOW").font(.caption2.weight(.semibold)).tracking(2).foregroundStyle(Theme.inkFaint)
                }
                PageRow {
                    HStack(spacing: 10) {
                        ForEach(rows) { row in
                            NavigationLink(value: PersonRoute(username: row.user.username)) {
                                HStack(spacing: 10) {
                                    PresenceAvatar(person: row.user, reading: true, size: 34)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(Words.firstName(row.user.displayName))
                                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                                        Text(row.book.title).font(.caption).foregroundStyle(Theme.inkMuted)
                                        Text(row.caption).font(.caption2).foregroundStyle(Theme.inkFaint)
                                    }
                                    .lineLimit(1)
                                    .frame(width: 140, alignment: .leading)
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 9)
                                .glassPanel(cornerRadius: 24, padding: 0)
                            }
                            .buttonStyle(.plain)
                            .friendMenu(row.user, bookId: row.book.id, corner: 24, margin: 0)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
        }
    }
}

/// The cheers on something of yours, as counts: you don't cheer yourself. Only the kinds
/// somebody gave. Same as CheerButtons with readOnly on the website.
struct CheerCounts: View {
    let counts: [CheerCount]

    var body: some View {
        let given = counts.filter { $0.count > 0 }
        if !given.isEmpty {
            HStack(spacing: 6) {
                ForEach(given) { c in
                    HStack(spacing: 3) {
                        Text(c.cheer.emoji)
                        Text("\(c.count)").font(.caption.monospacedDigit())
                    }
                    .font(.subheadline)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 28)
                    .foregroundStyle(Theme.inkMuted)
                    .overlay(Capsule().strokeBorder(Theme.line, lineWidth: 1))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(c.cheer.label), \(c.count)")
                }
            }
        }
    }
}

/// 👏 🔥 🎉 under a friend's progress. Tap to give, tap again to take back.
struct CheerBar: View {
    let counts: [CheerCount]
    var onToggle: (Cheer, Bool) -> Void

    var body: some View {
        HStack(spacing: 6) {
            ForEach(counts) { c in
                Button {
                    Haptics.tap()
                    onToggle(c.cheer, !c.mine)
                } label: {
                    HStack(spacing: 3) {
                        Text(c.cheer.emoji).pops(on: c.mine)
                        if c.count > 0 { Text("\(c.count)").font(.caption.monospacedDigit()).rollsNumber(c.count) }
                    }
                    .font(.subheadline)
                    // Stops growing at the first accessibility size, and the capsule grows with
                    // the emoji instead of cutting it off (a fixed 28pt did at AX sizes).
                    .dynamicTypeSize(...DynamicTypeSize.accessibility1)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 28)
                    .foregroundStyle(c.mine ? Theme.ink : Theme.inkMuted)
                    .background(Capsule().fill(c.mine ? Theme.accentSoft : Color.clear))
                    .overlay(Capsule().strokeBorder(c.mine ? Theme.accent : Theme.line, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(c.count > 0 ? "\(c.cheer.label), \(c.count)" : c.cheer.label)
                .accessibilityAddTraits(c.mine ? .isSelected : [])
            }
        }
    }
}
