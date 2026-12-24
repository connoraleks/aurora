import SwiftUI
import UniformTypeIdentifiers

/// Bring a reading history in from the export file Goodreads, StoryGraph, Hardcover or Amazon (Audible) gives.
/// Same engine as the website's Import page: the website reads and matches; this is the screen.
struct ImportBooksView: View {
    let api: AuroraAPI
    /// Called after books were added, merged, undone or swapped, so the Library reloads.
    var onChange: () async -> Void = {}

    private enum Stage {
        case pick
        case reading
        case ready(ParsedExport, fileName: String)
        case running(done: Int, total: Int, result: ImportChunkResult)
        case done(ImportChunkResult)
    }

    @Environment(\.dismiss) private var dismiss
    @State private var stage: Stage = .pick
    @State private var picking = false
    @State private var includeWantToRead = true
    @State private var includeReviews = true
    @State private var overview = ImportsOverview()
    /// Whose export steps are showing. Any of the three files is accepted whichever is picked.
    @State private var from: ImportSource = .goodreads
    @State private var undoing: ImportRecord?
    @State private var busyCheck: UUID?
    @State private var error: String?

    /// Rows per request: matched and saved well inside a request's time limit.
    private static let batch = 20

    private var isRunning: Bool {
        if case .running = stage { return true }
        return false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Bring your reading history with you. Books you already have here stay as they are; imports only fill in what's missing.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.inkMuted)
                    if !overview.checks.isEmpty { checks }
                    exportFile
                    if !overview.imports.isEmpty { history }
                }
                .padding(20)
                .frame(maxWidth: 700)
                .frame(maxWidth: .infinity)
            }
            .scrollContentBackground(.hidden)
            .ambientBackground()
            .navigationTitle("Import books")
            .usageScreen("Import")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem()
            .task { await loadOverview() }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.commaSeparatedText, .plainText, .text, .zip, .data]) { result in
                if case .success(let url) = result { read(url) }
            }
            .confirmationDialog(
                "Undo this import?",
                isPresented: Binding(get: { undoing != nil }, set: { if !$0 { undoing = nil } }),
                titleVisibility: .visible,
                presenting: undoing
            ) { record in
                Button("Undo import", role: .destructive) { undo(record) }
            } message: { _ in
                Text("Books it added leave your library, unless you've logged progress on them since. Books you already had keep what it filled in.")
            }
            .errorAlert($error)
        }
        .sheetClose("Done", disabled: isRunning)
        .interactiveDismissDisabled(isRunning)
    }

    // MARK: Export file

    /// How to get the export file out of each site.
    private static func steps(_ source: ImportSource) -> [String] {
        switch source {
        case .goodreads:
            [
                "On goodreads.com, open My Books, then Import and export (at the bottom of the left column).",
                "Tap Export Library and wait for the link, then download the file to Files.",
                "Choose that file here.",
            ]
        case .storygraph:
            [
                "On app.thestorygraph.com, open your profile menu and tap Manage Account.",
                "Near the bottom, tap Export StoryGraph Library and generate the export.",
                "When the file is ready, download it to Files, then choose it here.",
            ]
        case .hardcover:
            [
                "Sign in at hardcover.app and open your account's Exports page.",
                "Tap CSV Export, then Generate Export.",
                "When the export is ready, download the file to Files, then choose it here.",
            ]
        case .audible:
            [
                "Open Amazon's Request your data page, signed in to the Amazon account you use for Audible.",
                "Pick Audible, tap Submit Request, then confirm with the link Amazon emails you.",
                "Amazon sends your Audible data, usually within a day or two. Save the file it sends (Audible.zip, or File_000) to Files and choose it here. No need to unzip it.",
            ]
        }
    }

    private static func note(_ source: ImportSource) -> String {
        switch source {
        case .goodreads: "Goodreads only exports from its website. In Safari, use Request Desktop Website if the link is missing."
        case .storygraph: "The file has your ratings, reviews, tags, moods and every date you read."
        case .hardcover: "The file has your ratings, reviews, lists and every date you read. We never ask for your Hardcover password or API key."
        case .audible: "Finished books come in as read with the day you finished, books you listened to lately as reading, and the rest as want to read. Everything also goes on an \"Audible library\" shelf. We never ask for your Amazon password."
        }
    }

    private static func exportPage(_ source: ImportSource) -> URL {
        switch source {
        case .goodreads: URL(string: "https://www.goodreads.com/review/import")!
        case .storygraph: URL(string: "https://app.thestorygraph.com")!
        case .hardcover: URL(string: "https://hardcover.app/account/exports")!
        case .audible: URL(string: "https://www.amazon.com/hz/privacy-central/data-requests/preview.html")!
        }
    }

    private var exportFile: some View {
        VStack(alignment: .leading, spacing: 14) {
            Overline("From Goodreads, StoryGraph, Hardcover or Audible", color: Theme.accent)
            switch stage {
            case .pick:
                // Four names side by side where they fit (iPad, the open Duo); otherwise two rows
                // of buttons, so every source stays in sight (a menu would hide Audible).
                ViewThatFits(in: .horizontal) {
                    sourcePicker.pickerStyle(.segmented)
                    sourceGrid
                }
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(Self.steps(from).enumerated()), id: \.offset) { index, text in
                        step(index + 1, text)
                    }
                }
                Link(from == .audible ? "Open Request your data" : "Open \(from.label)", destination: Self.exportPage(from))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(Theme.accent)
                Text(Self.note(from))
                    .font(.footnote)
                    .foregroundStyle(Theme.inkFaint)
                Button("Choose \(from.label) file") { picking = true }
                    .buttonStyle(.pillWide)
            case .reading:
                HStack(spacing: 10) {
                    ProgressView()
                    Text("Reading your export…").foregroundStyle(Theme.inkMuted)
                }
            case .ready(let export, let fileName):
                ready(export, fileName: fileName)
            case .running(let done, let total, let result):
                VStack(alignment: .leading, spacing: 10) {
                    Text("Importing \(done) of \(total)…").font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    AuroraProgressBar(fraction: total > 0 ? Double(done) / Double(total) : 0, height: 6)
                    Text("\(result.added) added, \(result.merged) already here. Keep the app open until it's done.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                }
            case .done(let result):
                VStack(alignment: .leading, spacing: 10) {
                    Label("Import finished", systemImage: "checkmark.circle.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.accent)
                    Text(doneText(result)).foregroundStyle(Theme.inkMuted)
                    Button("Import another file") { stage = .pick }
                        .buttonStyle(.pillSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var sourceGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(ImportSource.allCases) { source in
                Button(source.label) { from = source }
                    .buttonStyle(PillButtonStyle(kind: from == source ? .primary : .secondary, fullWidth: true))
                    .accessibilityAddTraits(from == source ? .isSelected : [])
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Where your books are now")
    }

    private var sourcePicker: some View {
        Picker("Where your books are now", selection: $from) {
            ForEach(ImportSource.allCases) { source in
                Text(source.label).tag(source)
            }
        }
    }

    private func ready(_ export: ParsedExport, fileName: String) -> some View {
        let s = export.summary
        let count = export.rowCount(wantToRead: includeWantToRead)
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Competition.plural(s.total, "book")) in your \(export.source.label) export").font(.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(fileName).font(.footnote).foregroundStyle(Theme.inkFaint).lineLimit(1)
            }
            VStack(alignment: .leading, spacing: 4) {
                summaryLine(s.finished, "read")
                summaryLine(s.reading, "reading now")
                summaryLine(s.wantToRead, "want to read")
                summaryLine(s.didNotFinish, "did not finish")
                summaryLine(s.shelves, s.shelves == 1 ? "custom shelf" : "custom shelves")
                if export.skipped > 0 { summaryLine(export.skipped, export.skipped == 1 ? "row with nothing to import (skipped)" : "rows with nothing to import (skipped)") }
            }
            if s.wantToRead > 0 {
                Toggle(
                    export.source == .audible
                        ? "Import books I haven't started (\(s.wantToRead))"
                        : "Import my want-to-read list (\(s.wantToRead))",
                    isOn: $includeWantToRead
                )
            }
            if s.reviews > 0 {
                Toggle("Import my reviews (\(s.reviews))", isOn: $includeReviews)
            }
            Text("Finished dates come along, so books finished this year count toward your goal. Imports don't post to your friends' feeds.")
                .font(.footnote)
                .foregroundStyle(Theme.inkFaint)
            HStack {
                Button("Import \(Competition.plural(count, "book"))") { run(export, fileName: fileName) }
                    .buttonStyle(.pill)
                    .disabled(count == 0)
                Button("Cancel") { stage = .pick }
                    .buttonStyle(.pillSecondary)
            }
        }
        .tint(Theme.accent)
    }

    private func summaryLine(_ n: Int, _ label: String) -> some View {
        Group {
            if n > 0 {
                Text("\(n) ").fontWeight(.semibold).foregroundStyle(Theme.ink) + Text(label).foregroundStyle(Theme.inkMuted)
            }
        }
        .font(.subheadline)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(n)").font(.footnote.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 16)
            Text(text).font(.subheadline).foregroundStyle(Theme.inkMuted)
        }
    }

    private func doneText(_ r: ImportChunkResult) -> String {
        var parts = ["\(r.added) new \(r.added == 1 ? "book" : "books") added"]
        if r.merged > 0 { parts.append("\(r.merged) you already had \(r.merged == 1 ? "was" : "were") filled in") }
        var text = parts.joined(separator: ", ") + "."
        if r.unsure > 0 { text += " \(r.unsure) matched by title. Check \(r.unsure == 1 ? "it" : "them") above." }
        if r.failed > 0 { text += " \(r.failed) couldn't be saved; import the file again to retry \(r.failed == 1 ? "it" : "them")." }
        return text
    }

    // MARK: Check list

    private var checks: some View {
        VStack(alignment: .leading, spacing: 14) {
            Overline("Check these matches", color: Theme.accent)
            Text("These were matched by title and author. Keep the match, or use the details from your export.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
            ForEach(overview.checks) { check in
                HStack(alignment: .top, spacing: 12) {
                    BookCoverView(title: check.book.title, author: check.book.authors.first, url: check.book.coverUrl.flatMap(URL.init), width: 48)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(check.book.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                        Text(byline(check.book)).font(.footnote).foregroundStyle(Theme.inkMuted).lineLimit(1)
                        if let original = check.importOriginal?.title, original != check.book.title {
                            Text("Your export: \(original)").font(.footnote).foregroundStyle(Theme.inkFaint).lineLimit(2)
                        }
                        HStack(spacing: 8) {
                            Button("Looks right") { resolve(check, useOriginal: false) }
                                .buttonStyle(.smallPill)
                            Button("Wrong book") { resolve(check, useOriginal: true) }
                                .font(.footnote.weight(.medium))
                                .foregroundStyle(Theme.inkMuted)
                        }
                        .disabled(busyCheck != nil)
                        .padding(.top, 4)
                    }
                    Spacer(minLength: 0)
                }
                if check.id != overview.checks.last?.id { RowDivider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private func byline(_ book: ImportCheck.Book) -> String {
        let authors = book.authors.prefix(2).joined(separator: ", ")
        guard let year = book.publishedYear else { return authors }
        return authors.isEmpty ? String(year) : "\(authors) · \(year)"
    }

    // MARK: History

    private var history: some View {
        VStack(alignment: .leading, spacing: 12) {
            Overline("Your imports")
            ForEach(overview.imports) { record in
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(record.sourceLabel + (record.date.map { " · " + $0.formatted(date: .abbreviated, time: .omitted) } ?? ""))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(Theme.ink)
                        Text("\(record.added) added, \(record.merged) filled in")
                            .font(.footnote)
                            .foregroundStyle(Theme.inkMuted)
                    }
                    Spacer()
                    if record.undoneAt != nil {
                        Text("Undone").font(.footnote).foregroundStyle(Theme.inkFaint)
                    } else {
                        Button("Undo") { undoing = record }
                            .buttonStyle(.smallPill)
                            .disabled(isRunning)
                    }
                }
                if record.id != overview.imports.last?.id { RowDivider() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    // MARK: Actions

    private func loadOverview() async {
        if let fresh = try? await api.importsOverview() { overview = fresh }
    }

    private func read(_ url: URL) {
        stage = .reading
        Task {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                // Sent as it is: the website reads CSVs and Amazon's Audible zip alike.
                let data = try Data(contentsOf: url)
                let export = try await api.parseExport(data, fileName: url.lastPathComponent)
                from = export.source
                includeWantToRead = true
                includeReviews = true
                stage = .ready(export, fileName: url.lastPathComponent)
            } catch {
                stage = .pick
                self.error = (error as? SocialError)?.errorDescription ?? AuroraAPI.unreadableExport
            }
        }
    }

    private func run(_ export: ParsedExport, fileName: String) {
        let wantToRead = includeWantToRead
        let reviews = includeReviews
        let rows = wantToRead ? export.rows : export.rows.filter { ($0["status"] as? String) != "want_to_read" }
        let total = rows.count
        stage = .running(done: 0, total: total, result: ImportChunkResult())
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            defer { UIApplication.shared.isIdleTimerDisabled = false }
            let importId: UUID
            do {
                importId = try await api.startImport(source: export.source, fileName: fileName, total: total)
            } catch {
                stage = .ready(export, fileName: fileName)
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't start the import. Try again."
                return
            }
            var result = ImportChunkResult()
            var done = 0
            for start in stride(from: 0, to: total, by: Self.batch) {
                let chunk = Array(rows[start ..< min(start + Self.batch, total)])
                // One retry: a dropped connection shouldn't lose a batch.
                var chunkResult = try? await api.importRows(importId, rows: chunk, wantToRead: wantToRead, reviews: reviews)
                if chunkResult == nil {
                    try? await Task.sleep(for: .seconds(2))
                    chunkResult = try? await api.importRows(importId, rows: chunk, wantToRead: wantToRead, reviews: reviews)
                }
                let r = chunkResult ?? ImportChunkResult(failed: chunk.count)
                result.added += r.added
                result.merged += r.merged
                result.unsure += r.unsure
                result.failed += r.failed
                done += chunk.count
                stage = .running(done: done, total: total, result: result)
            }
            try? await api.finishImport(importId)
            stage = .done(result)
            await loadOverview()
            await onChange()
            // Covers for the new books, a batch at a time; reload once some arrive.
            if let changed = try? await api.refreshCovers(), changed > 0 { await onChange() }
        }
    }

    private func resolve(_ check: ImportCheck, useOriginal: Bool) {
        busyCheck = check.id
        Task {
            await perform($error) {
                try await api.resolveImportCheck(check.id, useOriginal: useOriginal)
                withAnimation { overview.checks.removeAll { $0.id == check.id } }
                if useOriginal { await onChange() }
            }
            busyCheck = nil
        }
    }

    private func undo(_ record: ImportRecord) {
        Task {
            await perform($error) {
                try await api.undoImport(record.id)
                await loadOverview()
                await onChange()
            }
        }
    }
}
