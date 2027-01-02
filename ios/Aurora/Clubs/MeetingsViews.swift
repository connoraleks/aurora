import EventKit
import EventKitUI
import SwiftUI

/// "Tue, Dec 9, 7:30 PM EST" in the reader's own time zone.
enum MeetingTime {
    static func text(_ date: Date, zone: TimeZone = .current) -> String {
        // Keep "Jan 4" and "7:00 PM EST" whole when the line wraps ("7:00" / "PM EST" read badly).
        return MeetingTime.keepTogether(DateFormatting.text(date, "EEE, MMM d, h:mm a zzz", zone: zone))
    }

    /// No-break spaces inside the day ("Jan 4") and the time ("7:00 PM EST"); the line may
    /// still break after each comma.
    static func keepTogether(_ text: String) -> String {
        text.split(separator: ",", omittingEmptySubsequences: false)
            .map { part in
                let trimmed = part.drop { $0 == " " }
                let lead = part.count - trimmed.count
                return String(repeating: " ", count: lead) + trimmed.replacingOccurrences(of: " ", with: "\u{00A0}")
            }
            .joined(separator: ",")
    }
}

/// A meeting's name, time, place and RSVP counts.
struct MeetingSummary: View {
    let meeting: Meeting

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(meeting.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            Text(MeetingTime.text(meeting.start) + (meeting.location.map { " · \($0)" } ?? ""))
                .font(.footnote).foregroundStyle(Theme.inkMuted)
            Text(meeting.rsvpSummary).font(.caption).foregroundStyle(Theme.inkFaint)
        }
    }
}

/// Going / Maybe / Can't make it. The current answer is highlighted; pressing it again clears it.
struct RsvpButtons: View {
    let mine: RsvpResponse?
    /// Saves the answer and reloads the page. The button you tapped shows as picked while this
    /// runs, so a tap never waits on the network to look like it landed.
    var onChange: @MainActor (RsvpResponse?) async -> Void
    /// The answer just tapped, until the reload has it: `.some(nil)` is "took my answer back".
    @State private var tapped: RsvpResponse??

    private var shown: RsvpResponse? { tapped ?? mine }

    private static let options: [(RsvpResponse, String)] = [("going", "Going"), ("maybe", "Maybe"), ("not_going", "Can't make it")]

    /// An answer in words: "Can't make it".
    static func label(_ response: RsvpResponse) -> String? { options.first { $0.0 == response }?.1 }

    var body: some View {
        // One under another when the three don't fit across (large text cut them to
        // "May…" and "Can'…").
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { buttons }
            VStack(alignment: .leading, spacing: 8) { buttons }
        }
    }

    private var buttons: some View {
        ForEach(Self.options, id: \.0) { value, label in
            Button(label) {
                let next: RsvpResponse? = shown == value ? nil : value
                Haptics.tap()
                tapped = .some(next)
                Task {
                    await onChange(next)
                    // The page has the saved answer by now, or the old one if saving failed.
                    if tapped == .some(next) { tapped = nil }
                }
            }
            .buttonStyle(.smallPill(selected: shown == value))
            .accessibilityAddTraits(shown == value ? .isSelected : [])
        }
    }
}

/// All of a club's meetings: upcoming, then recent past.
struct MeetingsView: View {
    let api: AuroraAPI
    let clubId: UUID
    @State private var upcoming: [Meeting] = []
    @State private var past: [Meeting] = []
    @State private var club: AuroraAPI.ClubDetail?
    @State private var me: UUID?
    @State private var loaded = false
    @State private var scheduling = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionCard(title: "Upcoming") {
                    if upcoming.isEmpty {
                        EmptyNote(loaded ? "Nothing scheduled" : "Loading…",
                                  detail: loaded ? (club?.myRole.isAdmin == true ? "Schedule the next meeting and members can RSVP." : "An admin will schedule the next one.") : nil)
                    }
                    ForEach(upcoming) { m in
                        VStack(alignment: .leading, spacing: 10) {
                            NavigationLink(value: ClubRoute.meeting(clubId: clubId, meetingId: m.id)) {
                                MeetingSummary(meeting: m).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            RsvpButtons(mine: m.mine(me)) { r in
                    await perform($error) { try await api.rsvp(meetingId: m.id, response: r) }
                    await load()
                }
                        }
                        .padding(.vertical, 8)
                        if m.id != upcoming.last?.id { RowDivider() }
                    }
                }
                if !past.isEmpty {
                    SectionCard(title: "Past") {
                        ForEach(past) { m in
                            NavigationLink(value: ClubRoute.meeting(clubId: clubId, meetingId: m.id)) {
                                MeetingSummary(meeting: m).frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.vertical, 8)
                            if m.id != past.last?.id { RowDivider() }
                        }
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 32)
            .readableColumn(WideLayout.underTitleWidth)
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationTitle("Meetings")
        .usageScreen("Club meetings")
        .floatingNavigationBar()
        .toolbar {
            if club?.myRole.isAdmin == true {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { scheduling = true } label: { Image(systemName: "plus").columnGlyph() }
                        .accessibilityLabel("Schedule a meeting")
                        .columnToolbarMeasured("meetings-add")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $scheduling) {
            MeetingFormSheet(api: api, clubId: clubId, books: club?.books ?? [], meeting: nil) { _ in await load() }
        }
        .errorAlert($error)
    }

    private func load() async {
        me = try? await api.currentUserId()
        async let clubTask = api.club(clubId)
        do {
            let result = try await api.meetings(clubId: clubId)
            upcoming = result.upcoming
            past = result.past
        } catch {
            if !loaded { self.error = "Couldn't load meetings. Pull to try again." }
        }
        club = (try? await clubTask) ?? club
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

/// One meeting: when and where, the book, notes, who's coming, RSVP and add to calendar.
struct MeetingDetailView: View {
    let api: AuroraAPI
    let clubId: UUID
    let meetingId: UUID
    @Environment(\.dismiss) private var dismiss
    @State private var meeting: Meeting?
    @State private var club: AuroraAPI.ClubDetail?
    @State private var me: UUID?
    @State private var loaded = false
    @State private var editing = false
    @State private var confirmDelete = false
    @State private var addingToCalendar = false
    @State private var reporting = false
    @State private var error: String?

    var body: some View {
        ScrollView {
            if let meeting {
                content(meeting)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 32)
                    .readableColumn(WideLayout.underTitleWidth)
            } else if loaded {
                ContentUnavailableView("Meeting not found", systemImage: "calendar", description: Text("It may have been canceled.").foregroundStyle(Theme.secondaryText))
                    .padding(.top, 60)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .ambientBackground()
        .scrollContentBackground(.hidden)
        .navigationBarTitleDisplayMode(.inline)
        .floatingNavigationBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                if meeting != nil {
                    Menu {
                        Group {
                            Button("Add to calendar", systemImage: "calendar.badge.plus") { addingToCalendar = true }
                            if club?.myRole.isAdmin == true {
                                Button("Edit", systemImage: "pencil") { editing = true }
                                Button("Delete meeting", systemImage: "trash", role: .destructive) { confirmDelete = true }
                            } else {
                                Button("Report", systemImage: "flag") { reporting = true }
                            }
                        }
                        .columnMenuItems()
                    } label: {
                        Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink)
                    }
                    .accessibilityLabel("Meeting options")
                    .columnToolbarMeasured("meeting-more")
                }
            }
        }
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $editing) {
            if let meeting { MeetingFormSheet(api: api, clubId: clubId, books: club?.books ?? [], meeting: meeting) { _ in await load() } }
        }
        .sheet(isPresented: $addingToCalendar) {
            if let meeting { CalendarEventSheet(meeting: meeting, clubName: club?.name).ignoresSafeArea() }
        }
        .sheet(isPresented: $reporting) {
            ReportSheet(api: api, subject: .meeting, subjectId: meetingId, title: "Report meeting")
        }
        .confirmationDialog("Delete this meeting?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    await perform($error) { try await api.deleteMeeting(meetingId, clubId: clubId) }
                    if error == nil { dismiss() }
                }
            }
        } message: {
            Text("Members' RSVPs go with it.")
        }
        .errorAlert($error)
    }

    private func content(_ m: Meeting) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                if let club { ClubNameLink(clubId: clubId, name: club.name) }
                Text(m.title).font(Theme.display(32)).foregroundStyle(Theme.ink)
                Text(MeetingTime.text(m.start)).foregroundStyle(Theme.inkMuted)
                if TimeZone(identifier: m.timezone).map({ $0.secondsFromGMT(for: m.start) != TimeZone.current.secondsFromGMT(for: m.start) }) == true,
                   let zone = TimeZone(identifier: m.timezone) {
                    Text("Club time: \(MeetingTime.text(m.start, zone: zone))").font(.footnote).foregroundStyle(Theme.inkFaint)
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text("Are you coming?").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                RsvpButtons(mine: m.mine(me)) { r in
                    await perform($error) { try await api.rsvp(meetingId: m.id, response: r) }
                    await load()
                }
                Button("Add to calendar") { addingToCalendar = true }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .glassPanel()

            VStack(alignment: .leading, spacing: 12) {
                if let location = m.location, !location.isEmpty {
                    Label(location, systemImage: "mappin.and.ellipse")
                }
                if let video = m.videoUrl, let url = URL(string: video) {
                    Link(destination: url) { Label("Join the video call", systemImage: "video") }
                        .foregroundStyle(Theme.accent)
                }
                if let book = m.clubBook?.book {
                    BookPageLink(bookId: book.id) {
                        HStack(spacing: 6) {
                            Label("Discussing \(book.title)", systemImage: "book").multilineTextAlignment(.leading)
                            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(Theme.inkFaint)
                                .accessibilityHidden(true)
                        }
                        .frame(minHeight: 44, alignment: .leading)
                    }
                    // The 44 pt tap area takes up the room of the line it is drawn as.
                    .padding(.vertical, -10)
                    if let clubBookId = m.clubBookId {
                        NavigationLink(value: ClubRoute.discussion(clubId: clubId, clubBookId: clubBookId)) { Text("Discussion") }
                            .buttonStyle(.smallPill)
                    }
                }
                if let notes = m.notes, !notes.isEmpty {
                    Text(notes).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
            }
            .font(.subheadline)
            .foregroundStyle(Theme.ink)
            // The pin, the camera and the book are different widths: one icon column, so the
            // place, the call and the book start on one line.
            .labelStyle(.iconColumn)
            .frame(maxWidth: .infinity, alignment: .leading)

            SectionCard(title: "Who's coming", subtitle: m.rsvpSummary) {
                let groups: [(String, String)] = [("going", "Going"), ("maybe", "Maybe"), ("not_going", "Can't make it")]
                ForEach(groups, id: \.0) { value, label in
                    let people = m.rsvps.filter { $0.response == value }
                    if !people.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(label).font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                            FlowLayout(spacing: 14) {
                                ForEach(people, id: \.userId) { r in
                                    let name = r.profile?.displayName ?? "Member"
                                    PersonLink(username: r.profile?.username, reach: 7) {
                                        HStack(spacing: 8) {
                                            SmallAvatar(url: r.profile?.avatarUrl, name: name, size: 30)
                                            Text(name).font(.subheadline).foregroundStyle(Theme.ink).lineLimit(1)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func load() async {
        me = try? await api.currentUserId()
        async let clubTask = api.club(clubId)
        meeting = try? await api.meeting(meetingId)
        club = (try? await clubTask) ?? club
        loaded = true
    }

    private func act(_ work: @escaping () async throws -> Void) {
        Task {
            await perform($error, work)
            await load()
        }
    }
}

/// Schedule or edit a meeting (club admins).
struct MeetingFormSheet: View {
    let api: AuroraAPI
    let clubId: UUID
    let books: [ClubBook]
    let meeting: Meeting?
    var onSaved: (UUID) async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var start: Date
    @State private var minutes: Int
    @State private var location: String
    @State private var videoUrl: String
    @State private var notes: String
    @State private var clubBookId: UUID?
    @State private var saving = false
    @State private var error: FormError?

    init(api: AuroraAPI, clubId: UUID, books: [ClubBook], meeting: Meeting?, onSaved: @escaping (UUID) async -> Void) {
        self.api = api
        self.clubId = clubId
        self.books = books
        self.meeting = meeting
        self.onSaved = onSaved
        let defaultStart: Date = {
            // Next week, 7 PM.
            let week = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
            return Calendar.current.date(bySettingHour: 19, minute: 0, second: 0, of: week) ?? week
        }()
        _title = State(initialValue: meeting?.title ?? "Book club")
        _start = State(initialValue: meeting?.start ?? defaultStart)
        let duration = meeting.flatMap { m in m.end.map { Int($0.timeIntervalSince(m.start) / 60) } } ?? 90
        _minutes = State(initialValue: [30, 60, 90, 120, 180].contains(duration) ? duration : 90)
        _location = State(initialValue: meeting?.location ?? "")
        _videoUrl = State(initialValue: meeting?.videoUrl ?? "")
        _notes = State(initialValue: meeting?.notes ?? "")
        _clubBookId = State(initialValue: meeting?.clubBookId ?? books.first { $0.status == "current" }?.id)
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        TextField("Title", text: $title)
                        DatePicker("Starts", selection: $start)
                        Picker("Length", selection: $minutes) {
                            Text("30 min").tag(30)
                            Text("1 hour").tag(60)
                            Text("1½ hours").tag(90)
                            Text("2 hours").tag(120)
                            Text("3 hours").tag(180)
                        }
                    }
                    Section {
                        TextField("Where (optional)", text: $location)
                        TextField("Video link, https://… (optional)", text: $videoUrl)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                    if !books.isEmpty {
                        Section {
                            Picker("Book", selection: $clubBookId) {
                                Text("None").tag(UUID?.none)
                                ForEach(books) { b in Text(b.book.title).tag(UUID?.some(b.id)) }
                            }
                        }
                    }
                    Section("Notes") {
                        TextField("Chapters to cover, what to bring…", text: $notes, axis: .vertical).lineLimit(3 ... 8)
                    }
                    FormErrorSection(error)
                }
                .themedRows()
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .showsFormError(error)
            .navigationTitle(meeting == nil ? "Schedule a meeting" : "Edit meeting")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton(saving ? "Saving…" : "Save") { save() }
                        .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .sheetClose("Cancel", unsaved: hasTyped)
    }

    /// Words typed here that closing would lose (the date and length are quick to set again).
    private var hasTyped: Bool {
        TypedText.changed(title, from: meeting?.title ?? "Book club")
            || TypedText.changed(location, from: meeting?.location ?? "")
            || TypedText.changed(videoUrl, from: meeting?.videoUrl ?? "")
            || TypedText.changed(notes, from: meeting?.notes ?? "")
    }

    private func save() {
        let video = videoUrl.trimmingCharacters(in: .whitespaces)
        if !video.isEmpty, !video.hasPrefix("https://") || video.contains(" ") {
            error = FormError("Video links must start with https://")
            return
        }
        func optional(_ s: String, _ max: Int) -> String? {
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            return t.isEmpty ? nil : String(t.prefix(max))
        }
        let input = AuroraAPI.MeetingInput(
            club_id: clubId,
            title: String(title.trimmingCharacters(in: .whitespaces).prefix(120)),
            starts_at: Timestamp.string(start),
            ends_at: Timestamp.string(start.addingTimeInterval(Double(minutes) * 60)),
            timezone: TimeZone.current.identifier,
            location: optional(location, 300),
            video_url: optional(video, 500),
            notes: optional(notes, 4000),
            club_book_id: clubBookId
        )
        saving = true
        error = nil
        Task {
            do {
                let id = try await api.saveMeeting(id: meeting?.id, input)
                await onSaved(id)
                dismiss()
            } catch {
                self.error = FormError((error as? SocialError)?.errorDescription ?? "Couldn't save the meeting.")
            }
            saving = false
        }
    }
}

/// The system's "new event" sheet, prefilled. iOS 17 lets apps show it without calendar access.
struct CalendarEventSheet: UIViewControllerRepresentable {
    let meeting: Meeting
    let clubName: String?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let event = EKEvent(eventStore: store)
        event.title = clubName.map { "\(meeting.title) · \($0)" } ?? meeting.title
        event.startDate = meeting.start
        event.endDate = meeting.end ?? meeting.start.addingTimeInterval(90 * 60)
        event.location = meeting.location
        event.notes = [meeting.notes, meeting.videoUrl].compactMap { $0 }.joined(separator: "\n\n")
        if let video = meeting.videoUrl { event.url = URL(string: video) }
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator { dismiss() } }

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let done: () -> Void
        init(done: @escaping () -> Void) { self.done = done }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) {
            done()
        }
    }
}
