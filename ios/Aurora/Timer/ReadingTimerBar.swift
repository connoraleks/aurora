import SwiftUI

/// The reading timer above the tabs while it runs or is paused (the website shows the same at
/// the top of every page; the Lock Screen shows it as a Live Activity): the clock, the book,
/// Pause or Resume, and Stop, which opens the log form with the time read filled in.
struct ReadingTimerBar: View {
    private var store = ReadingTimerStore.shared
    @State private var confirmingDiscard = false

    var body: some View {
        if let timer = store.timer {
            HStack(spacing: 4) {
                HStack(spacing: 12) {
                    Image(systemName: "timer")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Theme.accent)
                        .frame(width: 40, height: 40)
                        .background(Theme.accent.opacity(0.16), in: Circle())
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            clock(timer)
                                .font(.headline.monospacedDigit())
                                .foregroundStyle(Theme.ink)
                            if timer.isPaused {
                                Text(ReadingTimer.Words.paused).font(.caption.weight(.semibold)).foregroundStyle(Theme.inkMuted)
                            }
                        }
                        Text(store.title)
                            .font(.caption)
                            .foregroundStyle(Theme.inkMuted)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel(timer.isPaused ? "Reading timer paused, \(store.title)" : "Reading timer running, \(store.title)")

                barButton(timer.isPaused ? "play.fill" : "pause.fill", label: timer.isPaused ? ReadingTimer.Words.resume : ReadingTimer.Words.pause) {
                    Haptics.tap()
                    Task { await store.setPaused(!timer.isPaused) }
                }
                barButton("stop.fill", label: ReadingTimer.Words.stop) {
                    Haptics.tap()
                    Task { await store.stopAndLog() }
                }
                barButton("trash", label: ReadingTimer.Words.discard + " timer", size: 17, color: Theme.inkMuted) {
                    confirmingDiscard = true
                }
                .confirmationDialog("Discard this timer?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
                    Button(ReadingTimer.Words.discard, role: .destructive) { Task { await store.discard() } }
                } message: {
                    Text("The time you read isn't saved.")
                }
            }
            .padding(.leading, 10)
            .padding(.trailing, 4)
            .padding(.vertical, 8)
            .floatingBar(in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Theme.line))
            .shadow(color: .black.opacity(0.18), radius: 12, y: 4)
            .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }

    /// Counts up by itself while running; the time read while paused.
    @ViewBuilder private func clock(_ timer: ReadingTimer) -> some View {
        if timer.isPaused {
            Text(ReadingTimer.clock(timer.elapsedSeconds()))
        } else {
            Text(timer.runningSince, style: .timer)
        }
    }

    private func barButton(_ symbol: String, label: String, size: CGFloat = 20, color: Color = Theme.ink, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .swapsSymbol(symbol)
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Stop's log form: the book's usual Log progress sheet with the time read filled in. Saving
/// ends the timer; closing it leaves the timer paused.
struct ReadingTimerLogSheet: View {
    let api: AuroraAPI
    let logging: ReadingTimerStore.Logging
    @Environment(ShelfModel.self) private var shelf: ShelfModel?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let entry = shelf?.entry(id: logging.shelfEntryId) {
            LogProgressSheet(api: api, entry: entry, via: .timer, timing: true, timedMinutes: logging.minutes) {
                await ReadingTimerStore.shared.discard()
                await shelf?.load(force: true)
            }
        } else {
            NavigationStack {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Finding the book…").font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .themedSheet()
                .navigationTitle("Log progress")
                .navigationBarTitleDisplayMode(.inline)
                .sheetCloseToolbarItem()
            }
            .sheetClose("Cancel")
            // The timer may have started on the website, for a book this phone hasn't loaded yet.
            .task { await shelf?.load(force: true) }
        }
    }
}
