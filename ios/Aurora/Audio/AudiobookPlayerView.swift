import SwiftUI

/// The audiobook player's screen: the cover, the chapter playing, a bar to move within it,
/// play and skip, speed, sleep timer and the chapter list. The audio itself belongs to
/// `AudiobookPlayer`, so closing this screen doesn't stop it.
struct AudiobookPlayerView: View {
    let book: LocalBook
    let api: AuroraAPI?
    /// Start playing as it opens ("Listen" on a book's page); the bar above the tabs opens it as it is.
    var startsPlaying = false

    @Environment(LibraryStore.self) private var library
    @Environment(\.dismiss) private var dismiss
    private var player = AudiobookPlayer.shared

    @State private var scrub: Double?
    @State private var showsChapters = false
    @State private var linkingBook: LocalBook?
    @State private var confirmsRemove = false
    @State private var notice: Notice?
    /// Opening happens once: coming back from the chapter list mustn't start it playing again.
    @State private var didOpen = false
    @State private var club: AudioClub

    /// A line under the buttons for a moment.
    private struct Notice: Equatable {
        let text: String
        var symbol = "mappin.and.ellipse"
    }

    init(book: LocalBook, api: AuroraAPI?, startsPlaying: Bool = false) {
        self.book = book
        self.api = api
        self.startsPlaying = startsPlaying
        _club = State(initialValue: AudioClub(api: api))
    }

    /// The book as the library has it now (linked since it opened, say).
    private var current: LocalBook { library.book(id: book.id) ?? book }
    private var isLoaded: Bool { player.bookId == book.id }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                // Side by side when the screen is wider than tall (landscape, the unfolded Duo, iPad).
                let wide = geo.size.width > geo.size.height && geo.size.width >= 560
                Group {
                    if wide {
                        HStack(alignment: .center, spacing: 28) {
                            cover(maxSide: min(geo.size.height - 40, geo.size.width * 0.42))
                            // Centered beside the cover, and scrolls when the text is large.
                            ScrollView { controls.padding(.vertical, 12).frame(minHeight: geo.size.height) }
                                .scrollBounceBehavior(.basedOnSize)
                                .frame(maxWidth: 460)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 28)
                    } else {
                        // On a short screen (the folded Duo) the cover gives up room to a note
                        // under the buttons, which would otherwise start below the screen's edge.
                        let makesRoom = showsNote && geo.size.height < 700
                        ScrollView {
                            VStack(spacing: 22) {
                                cover(maxSide: min(geo.size.width - 96, geo.size.height * (makesRoom ? 0.24 : 0.4)))
                                controls
                            }
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                            .frame(maxWidth: 520)
                            .frame(maxWidth: .infinity)
                        }
                        .scrollBounceBehavior(.basedOnSize)
                    }
                }
            }
            .ambientBackground(cover: library.coverImage(for: current))
            .navigationBarTitleDisplayMode(.inline)
            .floatingNavigationBar()
            .toolbar {
                ToolbarItem(placement: .primaryAction) { moreMenu }
            }
            .sheetCloseToolbarItem()
        }
        .sheetClose("Close")
        .followsAppTheme()
        .usageScreen("Reader")
        .onAppear {
            player.screenAppeared()
            guard !didOpen else { return }
            didOpen = true
            if !isLoaded || startsPlaying { player.open(current, play: startsPlaying) }
            UsageStats.readerOpened(.audiobook)
        }
        .onDisappear { player.screenDisappeared() }
        // What the clubs say, for this book and as the audio reaches it.
        .task(id: current.auroraBookId) { club.start(bookId: current.auroraBookId) }
        .onChange(of: Int(player.position / 5)) { if isLoaded { club.feed.moved() } }
        .modifier(PassageSheets(feed: club.feed, totalPages: nil, draft: $club.draft, opened: $club.opened) { club in
            show("Posted to \(club.club.name)", symbol: "bubble.left")
            self.club.feed.refresh()
        })
        .sheet(isPresented: $showsChapters) {
            AudiobookChaptersSheet(isPresented: $showsChapters)
        }
        .sheet(item: $linkingBook) { book in
            if let api { LinkBookSheet(book: book, api: api, library: library) }
        }
        .confirmationDialog(current.isBorrowed ? "Remove this audiobook from your files?" : "Remove this audiobook from this \(DeviceName.casual)?", isPresented: $confirmsRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                BookPlaces.shared.remove(current, from: library)
                dismiss()
            }
        } message: {
            Text(current.isBorrowed ? BookLending.removeDetail
                : "Its files are deleted from this \(DeviceName.casual).\(current.home.map { " The copy in \($0.kind.yours) stays." } ?? "") Your progress stays in your library.")
        }
    }

    // MARK: - Cover

    private func cover(maxSide: CGFloat) -> some View {
        art(maxSide: maxSide)
            .overlay(alignment: .bottomTrailing) {
                if isLoaded { ClubGoingBy(club: club).padding(8) }
            }
    }

    /// Audiobook art is usually square, so it's shown whole rather than cut to a book's shape.
    @ViewBuilder
    private func art(maxSide: CGFloat) -> some View {
        let side = max(120, min(maxSide, 420))
        if let image = library.coverImage(for: current) {
            Image(uiImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .shadow(color: .black.opacity(0.3), radius: 18, y: 8)
                .frame(maxWidth: side, maxHeight: side)
                .accessibilityHidden(true)
        } else {
            BookCoverView(title: current.title, author: current.authors.first, width: side * 2 / 3)
                .accessibilityHidden(true)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text(current.title)
                    .font(Theme.display(24))
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                Text(byline)
                    .font(.subheadline)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)

            if let failure = player.failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(Theme.danger)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .glassPanel(cornerRadius: 16, padding: 14)
            }

            // A clubmate's says how long it is once it's open.
            if isLoaded, player.duration > 0 {
                chapterButton
                scrubber
                transport
                tools
                notes
            } else if player.failure == nil {
                ProgressView().padding(.vertical, 40)
            }
        }
        .settles(on: player.jumpBack)
        .settles(on: notice)
    }

    private var byline: String {
        var line = current.authorLine
        if let narrators = current.audio?.narrators, !narrators.isEmpty {
            line += " · Read by \(narrators.joined(separator: ", "))"
        }
        return line
    }

    /// The chapter playing; tap for the whole list.
    @ViewBuilder
    private var chapterButton: some View {
        if let title = player.chapterTitle {
            Button { showsChapters = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "list.bullet")
                    Text(title).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.weight(.bold))
                }
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 16)
                .frame(minHeight: 44)
                .background(Theme.surface, in: Capsule())
                .overlay(Capsule().stroke(Theme.line))
                .onCard()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chapter: \(title)")
            .accessibilityHint("Shows every chapter")
        }
    }

    /// A bar over the chapter playing (the whole book when it has no chapters), and where
    /// that is in the whole book underneath.
    private var scrubber: some View {
        let range = player.chapterRange
        let length = max(1, range.upperBound - range.lowerBound)
        let elapsed = min(length, max(0, scrub ?? (player.position - range.lowerBound)))
        return VStack(spacing: 6) {
            Slider(
                value: Binding(get: { elapsed }, set: { scrub = $0 }),
                in: 0 ... length
            ) { editing in
                if !editing, let target = scrub {
                    player.seek(to: range.lowerBound + target)
                    scrub = nil
                }
            }
            .tint(Theme.accent)
            .accessibilityLabel(player.chapters.isEmpty ? "Place in the book" : "Place in this chapter")
            .accessibilityValue("\(LogProgressSheet.mss(Int(elapsed))) of \(LogProgressSheet.mss(Int(length)))")

            HStack {
                Text(LogProgressSheet.mss(Int(elapsed)))
                Spacer()
                Text("-\(LogProgressSheet.mss(Int(length - elapsed)))")
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(Theme.inkMuted)
            .accessibilityHidden(true)

            Text(bookLine)
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .multilineTextAlignment(.center)
        }
    }

    /// "42% · 6h 12m left", and the speed when it changes how long that takes.
    private var bookLine: String {
        var line = "\(Percent.whole(player.percent))% · \(LogProgressSheet.hmWords(Int(player.timeLeft))) left"
        if player.speed != 1 { line += " at \(PlaybackSpeed.label(player.speed))" }
        return line
    }

    private var transport: some View {
        HStack(spacing: 0) {
            if !player.chapters.isEmpty {
                transportButton("backward.end.fill", size: 20, label: "Previous chapter") { player.previousChapter() }
            }
            transportButton("gobackward.15", size: 28, label: "Back 15 seconds") { player.skip(by: -AudiobookPlayer.skipBackSeconds) }
            Button {
                Haptics.tap()
                player.togglePlay()
            } label: {
                Group {
                    if player.isOpening {
                        ProgressView().tint(Theme.primaryInk)
                    } else {
                        Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                            .swapsSymbol(player.isPlaying)
                            .font(.system(size: 30, weight: .semibold))
                            .foregroundStyle(Theme.primaryInk)
                    }
                }
                .frame(width: 76, height: 76)
                .background(Theme.primary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isOpening ? "Opening" : player.isPlaying ? "Pause" : "Play")
            .disabled(player.isOpening)
            .frame(maxWidth: .infinity)
            transportButton("goforward.30", size: 28, label: "Forward 30 seconds") { player.skip(by: AudiobookPlayer.skipForwardSeconds) }
            if !player.chapters.isEmpty {
                transportButton("forward.end.fill", size: 20, label: "Next chapter") { player.nextChapter() }
            }
        }
    }

    private func transportButton(_ symbol: String, size: CGFloat, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: size, weight: .medium))
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 48, minHeight: 56)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .frame(maxWidth: .infinity)
    }

    /// Speed, sleep timer and a comment to the club: each its own button. Beside the cover on
    /// the unfolded phone three don't fit in a row.
    private var tools: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                playingTools
                commentTool
            }
            VStack(spacing: 10) {
                HStack(spacing: 10) { playingTools }
                commentTool
            }
        }
    }

    @ViewBuilder private var commentTool: some View {
        if club.isOn {
            Button { club.comment() } label: {
                toolLabel(symbol: "bubble.left", text: "Comment", isOn: club.draft != nil)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Tells your club what you thought of what you just heard")
        }
    }

    @ViewBuilder private var playingTools: some View {
        Menu {
            ForEach(PlaybackSpeed.choices, id: \.self) { rate in
                Button {
                    player.setSpeed(rate)
                } label: {
                    if rate == player.speed {
                        Label(PlaybackSpeed.label(rate), systemImage: "checkmark")
                    } else {
                        Text(PlaybackSpeed.label(rate))
                    }
                }
            }
        } label: {
            toolLabel(symbol: "gauge.with.dots.needle.50percent", text: PlaybackSpeed.label(player.speed), isOn: player.speed != 1)
        }
        .accessibilityLabel("Speed, \(PlaybackSpeed.label(player.speed))")

        Menu {
            sleepChoice(.off)
            ForEach(SleepTimer.minuteChoices, id: \.self) { sleepChoice(.minutes($0)) }
            if !player.chapters.isEmpty { sleepChoice(.endOfChapter) }
        } label: {
            toolLabel(symbol: player.sleepTimer == .off ? "moon.zzz" : "moon.zzz.fill", text: sleepText, isOn: player.sleepTimer != .off)
        }
        .accessibilityLabel(player.sleepTimer == .off ? "Sleep timer" : "Sleep timer, \(sleepText) left")
    }

    private var sleepText: String {
        guard player.sleepTimer != .off, let left = player.sleepRemaining else { return "Sleep" }
        return LogProgressSheet.mss(Int(left.rounded(.up)))
    }

    private func sleepChoice(_ timer: SleepTimer) -> some View {
        Button {
            player.setSleepTimer(timer)
        } label: {
            if timer == player.sleepTimer {
                Label(timer.label, systemImage: "checkmark")
            } else {
                Text(timer.label)
            }
        }
    }

    private func toolLabel(symbol: String, text: String, isOn: Bool = false) -> some View {
        HStack(spacing: 7) {
            Image(systemName: symbol)
            Text(text).monospacedDigit().lineLimit(1)
        }
        .font(.subheadline.weight(.semibold))
        .foregroundStyle(isOn ? Theme.accent : Theme.ink)
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, minHeight: 48)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(isOn ? Theme.accent : Theme.line))
        .onCard()
    }

    /// Whether `notes` has anything to say.
    private var showsNote: Bool {
        isLoaded && (player.jumpBack != nil || notice != nil || player.offersSetPlace || (!current.isLinked && api != nil))
    }

    /// The way back after a jump, moving your place on purpose, and tracking a file that isn't yet.
    @ViewBuilder
    private var notes: some View {
        if let back = player.jumpBack {
            ReaderJumpBackPill(
                title: "Back to \(LogProgressSheet.mss(Int(back)))",
                onBack: { player.goBack() },
                onDismiss: { player.dismissJumpBack() }
            )
        }
        if let notice {
            Label(notice.text, systemImage: notice.symbol)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .transition(.opacity)
        } else if player.offersSetPlace {
            VStack(spacing: 6) {
                Button {
                    setPlace()
                } label: {
                    Label("Set my place here", systemImage: "mappin.and.ellipse")
                }
                .buttonStyle(.pillSecondary)
                Text(player.isAwayFromPlace
                    ? "You skipped away from your place, so your progress hasn't moved. Keep listening here and it will."
                    : "This is before the place your library has for you.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.center)
            }
        }
        if !current.isLinked, api != nil {
            VStack(spacing: 8) {
                Text("Not tracked yet. Track it to log your listening and share it with friends.")
                    .font(.footnote)
                    .foregroundStyle(Theme.inkMuted)
                    .multilineTextAlignment(.center)
                Button("Track this audiobook") { linkingBook = current }
                    .buttonStyle(.smallPill)
            }
            .frame(maxWidth: .infinity)
            .glassPanel(cornerRadius: 16, padding: 14)
        }
    }

    private func setPlace() {
        let place = player.chapterTitle ?? Percent.text(player.percent)
        Task {
            do {
                try await player.setPlaceHere()
                show("Your place is now \(place)")
            } catch {
                show("Couldn't update your place. Try again when you're online.")
            }
        }
    }

    private func show(_ text: String, symbol: String = "mappin.and.ellipse") {
        let shown = Notice(text: text, symbol: symbol)
        notice = shown
        Task {
            try? await Task.sleep(for: .seconds(3))
            if notice == shown { notice = nil }
        }
    }

    private var moreMenu: some View {
        Menu {
            if api != nil {
                Button(current.isLinked ? "Change Book Worms link" : "Link to Book Worms", systemImage: "link") {
                    linkingBook = current
                }
            }
            if isLoaded {
                Button("Stop listening", systemImage: "stop.fill") {
                    player.stop()
                    dismiss()
                }
            }
            Button(current.isBorrowed ? "Remove from your files" : "Remove from this \(DeviceName.casual)", systemImage: "trash", role: .destructive) {
                confirmsRemove = true
            }
        } label: {
            Image(systemName: "ellipsis").foregroundStyle(Theme.ink).toolbarGlyph()
        }
        .accessibilityLabel("More")
    }
}

/// Every chapter of the audiobook that's playing: tap one to go there.
struct AudiobookChaptersSheet: View {
    @Binding var isPresented: Bool
    private var player = AudiobookPlayer.shared

    init(isPresented: Binding<Bool>) {
        _isPresented = isPresented
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    ForEach(Array(player.chapters.enumerated()), id: \.offset) { index, chapter in
                        let isCurrent = index == player.chapterIndex
                        let range = AudioMarks.range(of: index, in: player.chapters, total: player.duration)
                        Button {
                            player.goToChapter(index)
                            isPresented = false
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "speaker.wave.2.fill")
                                    .font(.caption)
                                    .foregroundStyle(Theme.accent)
                                    .opacity(isCurrent ? 1 : 0)
                                    .accessibilityHidden(true)
                                Text(chapter.title)
                                    .foregroundStyle(isCurrent ? Theme.accent : Theme.ink)
                                    .fontWeight(isCurrent ? .semibold : .regular)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(LogProgressSheet.mss(Int(range.upperBound - range.lowerBound)))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(Theme.inkMuted)
                            }
                            .frame(minHeight: 32)
                        }
                        .id(index)
                        .accessibilityLabel("\(chapter.title), \(LogProgressSheet.hmWords(Int(range.upperBound - range.lowerBound)))")
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                    .themedRows()
                }
                .onAppear {
                    if let index = player.chapterIndex { proxy.scrollTo(index, anchor: .center) }
                }
            }
            .themedForm()
            .navigationTitle("Chapters")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done") { isPresented = false }
        .followsAppTheme()
        .presentationDetents([.medium, .large])
    }
}

// MARK: - The bar above the tabs

/// What's playing, on every tab: the cover, the chapter, back 15 seconds and play. Tap it
/// for the player. It shows while an audiobook is loaded, playing or paused.
struct MiniPlayerBar: View {
    let cover: UIImage?
    let onOpen: () -> Void
    private var player = AudiobookPlayer.shared

    init(cover: UIImage?, onOpen: @escaping () -> Void) {
        self.cover = cover
        self.onOpen = onOpen
    }

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onOpen) {
                HStack(spacing: 12) {
                    Group {
                        if let cover {
                            Image(uiImage: cover).resizable().scaledToFill()
                        } else {
                            Theme.surfaceSunken.overlay(Image(systemName: "headphones").foregroundStyle(Theme.inkMuted))
                        }
                    }
                    .frame(width: 40, height: 40)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityHidden(true)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.title)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(player.chapterTitle ?? player.author ?? "Audiobook")
                            .font(.caption)
                            .foregroundStyle(Theme.inkMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Now playing: \(player.title)")
            .accessibilityHint("Opens the player")

            barButton("gobackward.15", label: "Back 15 seconds") { player.skip(by: -AudiobookPlayer.skipBackSeconds) }
            barButton(player.isPlaying ? "pause.fill" : "play.fill", label: player.isPlaying ? "Pause" : "Play") {
                Haptics.tap()
                player.togglePlay()
            }
        }
        .padding(.leading, 10)
        .padding(.trailing, 4)
        .padding(.vertical, 8)
        .floatingBar(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .bottom) {
            MiniPlayerProgress()
                .padding(.horizontal, 16)
        }
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line))
        .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
        .dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private func barButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .swapsSymbol(symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The hairline along the bar's foot. Its own view, so the twice-a-second clock redraws
/// this line and not the whole bar.
private struct MiniPlayerProgress: View {
    private var player = AudiobookPlayer.shared

    var body: some View {
        let range = player.chapterRange
        let length = max(1, range.upperBound - range.lowerBound)
        AuroraProgressBar(fraction: (player.position - range.lowerBound) / length, height: 2)
            .accessibilityHidden(true)
    }
}

private struct MiniPlayerInset: ViewModifier {
    let api: AuroraAPI
    @Environment(LibraryStore.self) private var library
    @State private var showsPlayer = false
    @State private var keyboardShowing = false
    @State private var barHeight: CGFloat = 0
    private var player = AudiobookPlayer.shared
    private var timer = ReadingTimerStore.shared

    init(api: AuroraAPI) {
        self.api = api
    }

    private var showsBar: Bool { (player.book != nil || timer.timer != nil) && !keyboardShowing }

    func body(content: Content) -> some View {
        content
            // The tab's NavigationStack doesn't pass the bar's inset on to its pages, so their
            // last row stopped behind the bar. Scroll margins do reach them.
            .contentMargins(.bottom, showsBar ? barHeight : nil, for: .scrollContent)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                // Not over the keyboard: a bar there crowds what's being typed.
                if showsBar {
                    VStack(spacing: 8) {
                        // The reading timer, over the audiobook when both are going.
                        if timer.timer != nil { ReadingTimerBar() }
                        if let book = player.book {
                            MiniPlayerBar(cover: library.coverImage(for: book)) { showsPlayer = true }
                        }
                    }
                    // Centered when flat; in one pane, not across the crease, when the Duo is
                    // half open like a book.
                    .readableColumn(560)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 6)
                    .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { barHeight = $0 }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }
            }
            .settles(on: player.bookId)
            .settles(on: timer.timer?.userBookId)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in keyboardShowing = true }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in keyboardShowing = false }
            // A sheet on iPhone. On iPad a sheet is a phone-sized card in the middle of the
            // screen, so the player takes the whole screen there, as it does from a book's page.
            .sheet(isPresented: presented(onPad: false)) { playerScreen }
            .fullScreenCover(isPresented: presented(onPad: true)) { playerScreen }
    }

    private static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    private func presented(onPad: Bool) -> Binding<Bool> {
        Binding(get: { showsPlayer && Self.isPad == onPad }, set: { showsPlayer = $0 })
    }

    @ViewBuilder private var playerScreen: some View {
        if let book = player.book {
            AudiobookPlayerView(book: book, api: api).closesForIncomingFile()
        }
    }
}

extension View {
    /// Shows the audiobook that's playing in a bar along the bottom of a tab, above the tab bar.
    func miniPlayer(api: AuroraAPI) -> some View {
        modifier(MiniPlayerInset(api: api))
    }
}
