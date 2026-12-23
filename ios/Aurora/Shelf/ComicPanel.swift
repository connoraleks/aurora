import SwiftUI

/// Catching up on a run from an issue's page: mark every earlier issue read at once. What kind
/// of comic a book is lives in Edit details (BookDetailsSheet).
struct ComicPanel: View {
    let api: AuroraAPI
    let bookId: UUID
    let comic: BookComic
    var onChange: () async -> Void

    @State private var through = ""
    @State private var withDate = false
    @State private var day = Date()
    @State private var working = false
    @State private var message: String?
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Catch up on the run").font(Theme.display(20)).foregroundStyle(Theme.ink)
            catchUp
            if let message { Text(message).font(.footnote).foregroundStyle(Theme.inkMuted) }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }
            Text("Comic details from Metron.").font(.caption2).foregroundStyle(Theme.inkFaint)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel()
        .task {
            if let position = comic.seriesPosition, position > 1, through.isEmpty {
                through = String(Int(position.rounded(.up)) - 1)
            }
        }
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
}
