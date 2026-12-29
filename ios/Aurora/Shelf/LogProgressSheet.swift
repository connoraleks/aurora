import PhotosUI
import SwiftUI

/// Log progress for a book read or listened to outside the app: percent, page, audiobook
/// time left or listened, or a chapter (with time in it). Audiobook listeners can fill it in
/// from a screenshot of the Audible player, read on the phone with Vision. Nothing is uploaded.
struct LogProgressSheet: View {
    let api: AuroraAPI
    let entry: ShelfEntry
    /// Where the sheet was opened from, for usage stats.
    let via: UsageStats.ProgressVia
    /// The reading timer is timing this book: its time is filled in and saving ends it.
    var timing = false
    var onSaved: () async -> Void
    @Environment(\.dismiss) private var dismiss

    enum Mode: String, Identifiable {
        case percent, page, timeLeft, timeListened, chapter
        var id: String { rawValue }
        var label: String {
            switch self {
            case .percent: "Percent"
            case .page: "Page"
            case .timeLeft: "Time left"
            case .timeListened: "Listened"
            case .chapter: "Chapter"
            }
        }

        /// The same words the website uses for its modes.
        var usageMode: UsageStats.ProgressMode {
            switch self {
            case .percent: .percent
            case .page: .page
            case .timeLeft: .left
            case .timeListened: .time
            case .chapter: .chapter
            }
        }
    }

    /// Nil until the reader says how they read it: Save asks, rather than guessing.
    @State private var format: ReadingFormat?
    @State private var mode: Mode
    @State private var percent: Double
    @State private var pageText = ""
    @State private var totalPagesText: String
    @State private var timeText = ""
    @State private var totalTimeText: String
    @State private var chapterIndex = 0
    @State private var chapterTimeText = ""
    @State private var chapterTimeIsLeft = false
    @State private var chapterLengthText = ""
    @State private var noteText = ""
    /// Time read in this sitting, in minutes (the timer's, or typed). Optional.
    @State private var minutesText: String
    /// What the timer's time says under the field (`ReadingTimer.logFill`).
    private let timerNote: String

    @State private var lists = Chapters.Lists()
    @State private var photo: PhotosPickerItem?
    @State private var isReadingPhoto = false
    @State private var photoNote: String?
    /// A screenshot filled the fields in, so the log counts as made that way.
    @State private var filledFromScreenshot = false
    /// The speed it showed, for your own pages an hour.
    @State private var shownSpeed: Double?
    @State private var isSaving = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var error: FormError?

    init(api: AuroraAPI, entry: ShelfEntry, via: UsageStats.ProgressVia, timing: Bool = false, timedMinutes: Int? = nil, onSaved: @escaping () async -> Void) {
        self.api = api
        self.entry = entry
        self.via = via
        self.timing = timing
        self.onSaved = onSaved
        let timed = ReadingTimer.logFill(timedMinutes: timedMinutes)
        _minutesText = State(initialValue: timed.minutes.map(String.init) ?? "")
        timerNote = timed.note
        let format = entry.format.flatMap(ReadingFormat.init)
        _format = State(initialValue: format)
        _mode = State(initialValue: Self.defaultMode(format))
        _percent = State(initialValue: entry.progressPercent)
        _totalPagesText = State(initialValue: entry.totalPages.map(String.init) ?? "")
        _totalTimeText = State(initialValue: entry.totalSeconds.map(Self.hm) ?? "")
    }

    private static func defaultMode(_ format: ReadingFormat?) -> Mode {
        switch format {
        case .audiobook: .timeLeft
        case .ebook, nil: .percent
        case .physical: .page
        }
    }

    private var chapters: [Chapters.Chapter] { Chapters.merge(lists) }

    private var modes: [Mode] {
        var list: [Mode] = switch format {
        case .physical: [.page, .percent]
        case .ebook, nil: [.percent, .page]
        case .audiobook: [.timeLeft, .timeListened, .percent]
        }
        // Always offered, like on the website: a book with no chapter list yet finds one
        // from Audible right in this tab, so nobody has to know about the Chapters card.
        list.append(.chapter)
        return list
    }

    /// The audiobook length to use: the reader's own, else the edition the chapter times came from.
    private var totalSeconds: Int? { Self.duration(totalTimeText) ?? lists.audioSeconds }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                Section {
                    Picker("Format", selection: $format) {
                        ForEach(ReadingFormat.allCases) { Text($0.label).tag(ReadingFormat?.some($0)) }
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: format) { _, new in
                        mode = Self.defaultMode(new)
                        error = nil
                    }
                    Picker("Log by", selection: $mode) {
                        ForEach(modes) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                // Up here, so that when Save asks for a format the choice is still on screen.
                FormErrorSection(error)

                if format == .audiobook { screenshotSection }

                inputs

                Section {
                    // At the largest text sizes the minutes go under the words, which keeps them whole.
                    let stacks = typeSize.isAccessibilitySize
                    let row = stacks ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout())
                    row {
                        Text(ReadingTimer.Words.timeRead).foregroundStyle(Theme.ink)
                        if !stacks { Spacer() }
                        HStack {
                            TextField(timing ? "0" : "Optional", text: $minutesText)
                                .keyboardType(.numberPad)
                                .multilineTextAlignment(stacks ? .leading : .trailing)
                                .frame(maxWidth: stacks ? .infinity : 110)
                                .accessibilityLabel("Time read, in minutes")
                            Text("min").foregroundStyle(Theme.inkMuted)
                        }
                    }
                } footer: {
                    Text(timing ? timerNote : "Counts toward a minutes goal and your hours.")
                }

                // No header: the other sections have none, and the placeholder says it's optional.
                Section {
                    TextField("Add a note (optional)", text: $noteText, axis: .vertical)
                        .lineLimit(2 ... 6)
                } footer: {
                    Text("Friends and clubmates can see it.")
                }

                Section {
                    if case .success(let result) = compute() {
                        Text(summary(result)).foregroundStyle(Theme.inkMuted)
                    }
                } footer: {
                    Text("Your clubs see discussion up to this point.")
                }
                if entry.status != "finished" {
                    Section {
                        AccentButton("I finished the book", systemImage: "checkmark.circle", action: finish)
                            .disabled(isSaving)
                    } footer: {
                        Text("Marks it read today. No page or time needed.")
                    }
                }
                }
                // Rows sit on the app's glass, like Notifications, not iOS's grey cards.
                .listRowBackground(Theme.surface.onCard())
            }
            // On iPad the sheet is page-size: keep the form's sliders and fields readable.
            .readableColumn()
            // The app's Paper / Night backdrop, like every other screen and Settings.
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .showsFormError(error)
            .navigationTitle("Log progress")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    ConfirmButton("Save", action: save).disabled(isSaving)
                }
            }
            .task { await loadChapters() }
            .onChange(of: photo) { _, item in
                guard let item else { return }
                Task { await readScreenshot(item) }
            }
        }
        .sheetClose("Cancel", unsaved: TypedText.changed(noteText))
        .presentationDetents([.large])
        .tallSheetOnPad()
    }

    private func loadChapters() async {
        guard let loaded = try? await api.chapterLists(bookId: entry.bookId) else { return }
        lists = loaded.lists
        if totalTimeText.isEmpty, let s = loaded.lists.audioSeconds, format == .audiobook {
            totalTimeText = Self.hm(s)
        }
        if let current = Chapters.chapter(at: entry.progressPercent, in: chapters) { chapterIndex = current.index }
    }

    // MARK: - Inputs

    /// The percent as typed digits, kept between 0 and 100.
    private var percentText: Binding<String> {
        Binding(
            get: { percent > 0 ? String(Percent.whole(percent)) : "" },
            set: { percent = min(100, max(0, Double($0.filter(\.isNumber).prefix(3)) ?? 0)) }
        )
    }

    /// Where page logging counts on from: the reader's last position in pages of their copy.
    private var fromPage: Int? {
        guard let total = Int(totalPagesText.trimmingCharacters(in: .whitespaces)) ?? entry.totalPages, total > 0, entry.progressPercent > 0 else { return nil }
        return Int((entry.progressPercent / 100 * Double(total)).rounded())
    }

    private func addPages(_ step: Int) {
        let typed = Int(pageText.trimmingCharacters(in: .whitespaces))
        var next = (typed ?? fromPage ?? 0) + step
        if let total = Int(totalPagesText.trimmingCharacters(in: .whitespaces)), total > 0 { next = min(total, next) }
        pageText = String(next)
    }

    @ViewBuilder private var inputs: some View {
        switch mode {
        case .percent:
            Section {
                HStack(spacing: 0) {
                    // Type the number your e-reader shows, or drag. "42%" reads as one number,
                    // the way the summary below writes it. It starts on the row's edge like the
                    // rows around it, in a box wide enough for "100%", so the slider never moves.
                    HStack(spacing: 0) {
                        TextField("0", text: percentText)
                            .keyboardType(.numberPad)
                            .font(Theme.displayFixed(28)) // the box is a fixed width
                            .monospacedDigit()
                            .fixedSize()
                            .accessibilityLabel("Percent read")
                        Text("%").font(Theme.displayFixed(28)).foregroundStyle(Theme.ink)
                    }
                    .frame(width: 88, alignment: .leading)
                    Slider(value: $percent, in: 0 ... 100, step: 1).padding(.leading, 12)
                }
            } footer: {
                Text("Type the percent your e-reader shows, or drag.")
            }
        case .page:
            Section {
                HStack {
                    TextField(fromPage.map(String.init) ?? "Page", text: $pageText).keyboardType(.numberPad)
                    Text("of").foregroundStyle(Theme.inkMuted)
                    TextField("Pages", text: $totalPagesText).keyboardType(.numberPad)
                }
                HStack(spacing: 8) {
                    ForEach([10, 25, 50], id: \.self) { step in
                        Button("+\(step)") { addPages(step) }
                            .buttonStyle(.smallPill)
                            .accessibilityLabel("Add \(step) pages")
                    }
                    Spacer(minLength: 0)
                }
            } footer: {
                Text(fromPage.map { "You were on page \($0). Type the page you're on now, or add to it." }
                    ?? "The page you're on, and how many pages your copy has.")
            }
        case .timeLeft, .timeListened:
            Section {
                HStack {
                    TextField(mode == .timeLeft ? "6:12" : "4:30", text: $timeText).keyboardType(.numbersAndPunctuation)
                    Text(mode == .timeLeft ? "left of" : "of").foregroundStyle(Theme.inkMuted)
                    TextField("10:05", text: $totalTimeText).keyboardType(.numbersAndPunctuation)
                }
            } footer: {
                Text("h:mm, or 6h 12m. Use the whole book's time at 1× speed. In Audible, tap ⋯, Player settings, and show the time left for the whole title.")
            }
        case .chapter where chapters.isEmpty:
            ChapterFinderSection(api: api, entry: entry) { await loadChapters() }
        case .chapter:
            Section {
                Picker("Chapter", selection: $chapterIndex) {
                    ForEach(chapters) { c in Text(c.title).tag(c.index) }
                }
                if format == .audiobook {
                    HStack {
                        TextField("14:03", text: $chapterTimeText).keyboardType(.numbersAndPunctuation)
                        Picker("", selection: $chapterTimeIsLeft) {
                            Text("in").tag(false)
                            Text("left").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 120)
                    }
                    if chapters.indices.contains(chapterIndex), chapters[chapterIndex].audioStart == nil {
                        HStack {
                            Text("Chapter length").foregroundStyle(Theme.inkMuted)
                            TextField("42:10", text: $chapterLengthText).keyboardType(.numbersAndPunctuation)
                        }
                    }
                }
            } footer: {
                Text(format == .audiobook
                    ? "The chapter time from your player, m:ss. Leave it empty for the start of the chapter."
                    : "Logs the start of the chapter.")
            }
        }
    }

    private var screenshotSection: some View {
        Section {
            PhotosPicker(selection: $photo, matching: .screenshots) {
                Label(isReadingPhoto ? "Reading screenshot…" : "Fill in from a screenshot", systemImage: "text.viewfinder")
                    .accentWords()
            }
            .disabled(isReadingPhoto)
            if let photoNote { Text(photoNote).font(.footnote).foregroundStyle(Theme.inkMuted) }
            NavigationLink {
                AudibleAutoLogView()
            } label: {
                Label("Log Audible without opening Book Worms", systemImage: "square.and.arrow.up")
            }
        } footer: {
            Text("A screenshot of the Audible player. It's read on your \(DeviceName.model), not uploaded.")
        }
    }

    // MARK: - Screenshot

    private func readScreenshot(_ item: PhotosPickerItem) async {
        isReadingPhoto = true
        defer {
            isReadingPhoto = false
            photo = nil
        }
        guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data)?.cgImage else {
            photoNote = "Couldn't open that picture."
            return
        }
        let text = await ScreenText.recognize(in: image)
        let r = PlayerScreenshot.read(text, chapters: chapters)
        shownSpeed = r.speed
        var parts: [String] = []
        if let t = r.chapterTitle { parts.append(t) }
        if let e = r.chapterElapsed { parts.append("\(Self.mss(e)) in") }
        if let left = r.bookLeft {
            let speed = (r.speed ?? 1) != 1 ? " at \(r.speed!.formatted())×" : ""
            parts.append("\(Self.hmWords(left)) left\(speed)")
        }
        let read = "Read \(parts.joined(separator: " · ")). Check it, then save."
        let knownTotal = Self.duration(totalTimeText) ?? lists.audioSeconds

        if let left = r.bookLeft, let total = knownTotal {
            // The book's time left is exact when its length is known.
            mode = .timeLeft
            timeText = Self.hm(Int((Double(left) * (r.speed ?? 1)).rounded()))
            if totalTimeText.isEmpty { totalTimeText = Self.hm(total) }
            photoNote = read
            filledFromScreenshot = true
        } else if let index = r.chapterIndex {
            // No length yet: the chapter, and how far into it, place it just as well.
            mode = .chapter
            chapterIndex = index
            if let e = r.chapterElapsed {
                chapterTimeText = Self.mss(e)
                chapterTimeIsLeft = false
            } else if let l = r.chapterLeft {
                chapterTimeText = Self.mss(l)
                chapterTimeIsLeft = true
            }
            if let e = r.chapterElapsed, let l = r.chapterLeft { chapterLengthText = Self.mss(e + l) }
            photoNote = read
            filledFromScreenshot = true
        } else if let left = r.bookLeft {
            mode = .timeLeft
            timeText = Self.hm(Int((Double(left) * (r.speed ?? 1)).rounded()))
            photoNote = read + " Add the audiobook's length to finish (it's on the book's page in Audible)."
        } else if let title = r.chapterTitle {
            photoNote = "Found \"\(title)\" but not the book's time left. Show the whole title's time left in Audible's player settings, or add this book's chapters on its page."
        } else {
            photoNote = "Couldn't find the chapter or time left. Screenshot the full player screen."
        }
    }

    // MARK: - Saving

    struct Result {
        var percent: Double
        var page: Int?
        var positionSeconds: Int?
        var totalPages: Int?
        var totalSeconds: Int?
        var chapter: String?
    }

    enum Outcome {
        case success(Result)
        case failure(String)
    }

    private func compute() -> Outcome {
        switch mode {
        case .percent:
            return .success(Result(percent: percent, chapter: Chapters.chapter(at: percent, in: chapters)?.title))
        case .page:
            guard let page = Int(pageText.trimmingCharacters(in: .whitespaces)) else { return .failure("Enter the page you're on.") }
            guard let total = Int(totalPagesText.trimmingCharacters(in: .whitespaces)), total > 0, total <= 50000 else {
                return .failure("Enter how many pages your copy has.")
            }
            guard page <= total else { return .failure("That page is past the end of the book.") }
            let p = Chapters.clamp(Double(page) / Double(total) * 100)
            return .success(Result(percent: p, page: page, totalPages: total, chapter: Chapters.chapter(at: p, in: chapters)?.title))
        case .timeLeft, .timeListened:
            guard let value = Self.duration(timeText) else { return .failure("Enter the time, like 6:12 or 6h 12m.") }
            guard let total = Self.duration(totalTimeText), total > 0 else { return .failure("Enter the audiobook's length, like 10:05.") }
            guard value <= total else { return .failure("That's more than the whole audiobook.") }
            let position = mode == .timeLeft ? total - value : value
            let p = Chapters.sameAudioEdition(book: lists.audioSeconds, listener: total)
                ? Chapters.percent(fromAudio: position, total: total, chapters: chapters)
                : Chapters.clamp(Double(position) / Double(total) * 100)
            return .success(Result(percent: p, positionSeconds: position, totalSeconds: total, chapter: Chapters.chapter(at: p, in: chapters)?.title))
        case .chapter:
            guard chapters.indices.contains(chapterIndex) else { return .failure("Pick a chapter.") }
            let c = chapters[chapterIndex]
            var p = c.startPercent
            if format == .audiobook, !chapterTimeText.trimmingCharacters(in: .whitespaces).isEmpty {
                guard let t = Self.clock(chapterTimeText) else { return .failure("Enter the chapter time like 14:03.") }
                let fallback = Self.clock(chapterLengthText) ?? Self.duration(chapterLengthText)
                p = Chapters.percent(in: c, time: chapterTimeIsLeft ? .left(t) : .elapsed(t), fallbackLength: fallback)
            }
            var position: Int?
            if format == .audiobook, c.audioStart != nil, let total = lists.audioSeconds {
                position = Chapters.audio(fromPercent: p, total: total, chapters: chapters)
            }
            return .success(Result(percent: p, positionSeconds: position, totalSeconds: position != nil ? lists.audioSeconds : nil, chapter: c.title))
        }
    }

    private func summary(_ r: Result) -> String {
        var s = "Saves as \(Percent.text(r.percent))"
        if let c = r.chapter { s += " · \(c)" }
        return s
    }

    /// The typed time read (nil when empty), or an error message when it isn't a time.
    private func minutesRead() -> (minutes: Int?, error: String?) {
        let text = minutesText.trimmingCharacters(in: .whitespaces)
        if text.isEmpty { return (nil, nil) }
        guard let minutes = Int(text), (1 ... ReadingTimer.maxMinutes).contains(minutes) else {
            return (nil, "Enter the time read in minutes, like 25.")
        }
        return (minutes, nil)
    }

    private func save() {
        guard let format else {
            error = FormError("Pick Paper, Ebook or Audiobook first.")
            return
        }
        let (minutes, minutesError) = minutesRead()
        if let minutesError {
            error = FormError(minutesError)
            return
        }
        switch compute() {
        case .failure(let message):
            error = FormError(message)
        case .success(let r):
            isSaving = true
            error = nil
            Task {
                do {
                    try await api.logManualProgress(
                        entry: entry, format: format.rawValue, percent: r.percent, page: r.page,
                        positionSeconds: r.positionSeconds, totalPages: r.totalPages, totalSeconds: r.totalSeconds, chapter: r.chapter,
                        note: noteText,
                        minutes: minutes,
                        mode: mode.usageMode, via: filledFromScreenshot ? .screenshot : via,
                        shownSpeed: format == .audiobook ? shownSpeed : nil
                    )
                    // Saved: close now; the shelf catches up behind the sheet.
                    Perf.mark("log.saved")
                    Haptics.success()
                    dismiss()
                    await onSaved()
                } catch {
                    self.error = FormError(ErrorText.reason(error))
                }
                isSaving = false
            }
        }
    }

    private func finish() {
        let (minutes, minutesError) = minutesRead()
        if let minutesError {
            error = FormError(minutesError)
            return
        }
        isSaving = true
        error = nil
        Task {
            do {
                var finished = entry
                // Picked here on the way: that's how they read it. Left alone, finishing says nothing about it.
                if let format, format.rawValue != entry.format {
                    try await api.setFormat(format, for: [entry.id])
                    finished.format = format.rawValue
                }
                try await api.finishToday(finished, via: via, note: noteText, minutes: minutes)
                Haptics.success()
                dismiss()
                await onSaved()
            } catch {
                self.error = FormError(ErrorText.reason(error))
            }
            isSaving = false
        }
    }

    // MARK: - Times

    /// "6:12" (h:mm), "1:02:03", "6h 12m", "6h", "45m" → seconds. Mirrors parseDuration on the web.
    static func duration(_ text: String) -> Int? {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        guard !t.isEmpty else { return nil }
        if t.contains("h") || t.contains("m") {
            let h = t.range(of: #"(\d+)\s*h"#, options: .regularExpression).flatMap { Int(t[$0].filter(\.isNumber)) }
            let m = t.range(of: #"(\d+)\s*m"#, options: .regularExpression).flatMap { Int(t[$0].filter(\.isNumber)) }
            guard h != nil || m != nil else { return nil }
            return (h ?? 0) * 3600 + (m ?? 0) * 60
        }
        let parts = t.split(separator: ":").map { Int($0) }
        guard parts.count == 2 || parts.count == 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        let n = parts.map { $0! }
        guard n.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return n[0] * 3600 + n[1] * 60 + (n.count == 3 ? n[2] : 0)
    }

    /// A time inside a chapter: "14:03" is m:ss, "1:02:41" is h:mm:ss.
    static func clock(_ text: String) -> Int? {
        var t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("-") { t.removeFirst() }
        let parts = t.split(separator: ":").map { Int($0) }
        guard parts.count == 2 || parts.count == 3, parts.allSatisfy({ $0 != nil }) else { return nil }
        let n = parts.map { $0! }
        guard n.dropFirst().allSatisfy({ $0 < 60 }) else { return nil }
        return n.count == 2 ? n[0] * 60 + n[1] : n[0] * 3600 + n[1] * 60 + n[2]
    }

    static func hm(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return "\(s / 3600):" + String(format: "%02d", (s % 3600) / 60)
    }

    /// "8h 7m".
    static func hmWords(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? "\(s / 3600)h \((s % 3600) / 60)m" : "\(s / 60)m"
    }

    static func mss(_ seconds: Int) -> String {
        let s = max(0, seconds)
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? "\(h):" + String(format: "%02d:%02d", m, sec) : "\(m):" + String(format: "%02d", sec)
    }
}
