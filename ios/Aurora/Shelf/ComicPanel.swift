import SwiftUI

/// Comic details on a book's page: catching up on a run (mark every earlier issue read at
/// once), and saying what kind of comic a book is. Matches the website's "Comic" card.
struct ComicPanel: View {
    let api: AuroraAPI
    let bookId: UUID
    let comic: BookComic?
    /// The book page shows catching up in the page and the kind picker in a sheet.
    var parts: Parts = .all
    var onChange: () async -> Void

    enum Parts { case all, catchUp, kind }
    @State private var through = ""
    @State private var withDate = false
    @State private var day = Date()
    @State private var kind: ComicKind = .graphicNovel
    @State private var userId: UUID?
    @State private var working = false
    @State private var message: String?
    @State private var error: String?

    private var canCatchUp: Bool { parts != .kind && comic?.metronSeriesId != nil && comic?.kind == .issue }
    private var canSetKind: Bool {
        guard parts != .catchUp else { return false }
        guard let comic else { return true }
        return comic.metronSeriesId == nil && comic.createdBy != nil && comic.createdBy == userId
    }

    var body: some View {
        Group {
            if canCatchUp || canSetKind { panel }
        }
        // Outside the panel: who made the comic decides whether the panel shows at all.
        .task {
            userId = try? await api.currentUserId()
            if let position = comic?.seriesPosition, position > 1, through.isEmpty {
                through = String(Int(position.rounded(.up)) - 1)
            }
            if let current = comic?.comicKind { kind = current }
        }
    }

    private var panel: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(parts == .catchUp ? "Catch up on the run" : comic == nil ? "Is it a comic?" : "Comic").font(Theme.display(20)).foregroundStyle(Theme.ink)
            if canCatchUp { catchUp }
            if canSetKind { kindPicker }
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.inkMuted) }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
            if comic?.metronSeriesId != nil {
                Text("Comic details from Metron.").font(.caption2).foregroundStyle(Theme.inkFaint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
    }

    private var catchUp: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Mark earlier issues read").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
            HStack(spacing: 8) {
                Text("Issues #1 to #").font(.subheadline).foregroundStyle(Theme.inkMuted)
                TextField("12", text: $through)
                    .keyboardType(.decimalPad)
                    .frame(width: 70)
                    .glassField()
            }
            Toggle("On a date", isOn: $withDate.animation()).font(.subheadline).tint(Theme.accent)
            if withDate {
                DatePicker("Read on", selection: $day, in: ...Date(), displayedComponents: .date)
                    .font(.subheadline)
            }
            Button(working ? "Marking…" : "Mark read") { markRead() }
                .buttonStyle(.pillSecondary)
                .disabled(working || Double(through.replacingOccurrences(of: ",", with: ".")) == nil)
        }
    }

    private var kindPicker: some View {
        HStack(spacing: 10) {
            Picker("Kind", selection: $kind) {
                ForEach(ComicKind.allCases) { Text($0.label).tag($0) }
            }
            .tint(Theme.ink)
            Button(comic == nil ? "Mark as comic" : "Change") { setKind() }
                .buttonStyle(.pillSecondary)
                .disabled(working)
        }
    }

    private func markRead() {
        guard let n = Double(through.replacingOccurrences(of: ",", with: ".")) else { return }
        working = true
        error = nil
        message = nil
        let dayString = withDate ? FinishDateSheet.localDay.string(from: day) : nil
        Task {
            do {
                let marked = try await api.catchUpComics(bookId: bookId, through: n, finishedOn: dayString)
                message = marked == 0 ? "You'd already read all of those." : "Marked \(marked) \(marked == 1 ? "issue" : "issues") read."
                await onChange()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't mark those issues read. Try again."
            }
            working = false
        }
    }

    private func setKind() {
        working = true
        error = nil
        Task {
            do {
                try await api.setComicKind(bookId: bookId, kind: kind)
                await onChange()
            } catch {
                self.error = (error as? SocialError)?.errorDescription ?? "Couldn't save that."
            }
            working = false
        }
    }
}
