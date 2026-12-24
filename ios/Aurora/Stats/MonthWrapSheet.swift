import SwiftUI

/// The monthly wrap: pick a month, switch on up to four of its numbers, keep or drop the
/// covers, then see the picture and share it. The website works out the months and draws the
/// picture, so it reads the same as on the site.
struct MonthWrapSheet: View {
    let api: AuroraAPI
    @Environment(\.dismiss) private var dismiss
    @State private var months: [MonthWrap.Month]?
    @State private var failed = false
    @State private var month = ""
    /// What was switched on for each month, so going back to a month finds it as it was left.
    @State private var picks: [String: [MonthWrap.Stat]] = [:]
    @State private var covers = true
    @State private var picture: ShareCard.Request?

    private var current: MonthWrap.Month? { months?.first { $0.month == month } ?? months?.first }

    var body: some View {
        NavigationStack {
            Group {
                if let current, let months {
                    choices(current, months)
                } else if months != nil {
                    ContentUnavailableView(
                        "Nothing to wrap yet",
                        systemImage: "calendar",
                        description: Text("Finish a book or log some reading and the month shows up here.").foregroundStyle(Theme.secondaryText)
                    )
                } else if failed {
                    ContentUnavailableView {
                        Label("Couldn't load your months", systemImage: "wifi.slash")
                    } description: {
                        Text("Check your connection and try again.").foregroundStyle(Theme.secondaryText)
                    } actions: {
                        Button("Try again") { Task { await load() } }
                    }
                } else {
                    ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .navigationTitle("My month in books")
            .navigationBarTitleDisplayMode(.inline)
            .sheetCloseToolbarItem(.trailing)
        }
        .sheetClose("Done")
        .task { await load() }
        .sheet(item: $picture) { ShareCardSheet(api: api, request: $0) }
    }

    private func choices(_ current: MonthWrap.Month, _ months: [MonthWrap.Month]) -> some View {
        let picked = picks[current.month] ?? MonthWrap.defaultPicks(current.available)
        return Form {
            Section {
                Picker("Month", selection: $month) {
                    ForEach(months) { Text($0.title).tag($0.month) }
                }
            }
            Section {
                ForEach(current.stats) { line in
                    // A number a full picture has no room for reads dimmer, like its switch.
                    let waits = !picked.contains(line.stat) && !MonthWrap.canToggle(picked, line.stat)
                    Toggle(isOn: Binding(
                        get: { picked.contains(line.stat) },
                        set: { _ in picks[current.month] = MonthWrap.toggle(picked, line.stat) }
                    )) {
                        Text(line.text).foregroundStyle(waits ? Theme.inkMuted : Theme.ink)
                    }
                    .disabled(!MonthWrap.canToggle(picked, line.stat))
                }
                if current.hasCovers {
                    Toggle("The month's covers", isOn: $covers)
                }
            } header: {
                Text("On the picture (up to \(MonthWrap.max))")
            } footer: {
                Text(picked.count >= MonthWrap.max
                    ? "That's a full picture. Switch one off to swap in another."
                    : current.available.contains(.books)
                        ? "Imported books count as finished. Pages, time and days come from what you logged."
                        : "Pages, time and days come from what you logged.")
            }
            Section {
                Button {
                    picture = ShareCard.Request(.month(month: current.month, title: current.title, show: picked, covers: covers && current.hasCovers))
                } label: {
                    Label("See the picture", systemImage: "photo").frame(maxWidth: .infinity)
                }
                .buttonStyle(.pillWide)
                .onPage()
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .themedForm()
        .tint(Theme.accent)
    }

    private func load() async {
        failed = false
        do {
            let loaded = try await api.monthWraps()
            months = loaded
            if !loaded.contains(where: { $0.month == month }) {
                month = MonthWrap.defaultMonth(loaded.map(\.month), today: MonthWrap.today()) ?? ""
            }
        } catch {
            failed = true
        }
    }
}
