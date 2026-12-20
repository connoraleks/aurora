import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

/// The reading timer on the Lock Screen and in the Dynamic Island. The app starts and ends it
/// (`ReadingTimerStore`); the clock counts by itself, and Pause or Resume runs
/// `ToggleReadingTimerIntent`. Stop and log happens in the app, where the log form is.
struct ReadingTimerLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: ReadingTimerAttributes.self) { context in
            TimerLockScreenView(attributes: context.attributes, state: context.state)
                .activityBackgroundTint(WidgetTheme.bg.opacity(0.88))
                .activitySystemActionForegroundColor(WidgetTheme.ink)
                .widgetURL(link(context.attributes))
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label {
                        Text(context.state.isPaused ? "Paused" : "Reading")
                    } icon: {
                        Image(systemName: "book.fill")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(WidgetTheme.accent)
                    .padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    TimerClock(state: context.state)
                        .font(.title3.monospacedDigit().weight(.semibold))
                        .foregroundStyle(WidgetTheme.ink)
                        .padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 12) {
                        Text(context.attributes.title)
                            .font(WidgetTheme.display(15))
                            .foregroundStyle(WidgetTheme.ink)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        TimerToggleButton(state: context.state)
                    }
                    .padding(.horizontal, 4)
                }
            } compactLeading: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "book.fill")
                    .foregroundStyle(WidgetTheme.accent)
                    .accessibilityLabel(context.state.isPaused ? "Reading timer, paused" : "Reading timer")
            } compactTrailing: {
                TimerClock(state: context.state)
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(WidgetTheme.ink)
                    .frame(maxWidth: 52)
            } minimal: {
                Image(systemName: context.state.isPaused ? "pause.fill" : "book.fill")
                    .foregroundStyle(WidgetTheme.accent)
                    .accessibilityLabel("Reading timer")
            }
            .widgetURL(link(context.attributes))
            .keylineTint(WidgetTheme.accent)
        }
    }

    private func link(_ attributes: ReadingTimerAttributes) -> URL {
        attributes.bookId.map(AuroraLink.book) ?? AuroraLink.home
    }
}

/// The Lock Screen banner: the book, the clock, and Pause or Resume.
private struct TimerLockScreenView: View {
    let attributes: ReadingTimerAttributes
    let state: ReadingTimerAttributes.ContentState

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text(state.isPaused ? "READING TIMER · PAUSED" : "READING TIMER")
                    .font(WidgetTheme.overline)
                    .tracking(0.8)
                    .foregroundStyle(WidgetTheme.accent)
                Text(attributes.title)
                    .font(WidgetTheme.display(17))
                    .foregroundStyle(WidgetTheme.ink)
                    .lineLimit(1)
                if let author = attributes.author, !author.isEmpty {
                    Text(author)
                        .font(.caption)
                        .foregroundStyle(WidgetTheme.inkMuted)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            TimerClock(state: state)
                .font(.system(size: 30, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(WidgetTheme.ink)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 110, alignment: .trailing)
            TimerToggleButton(state: state)
        }
        .padding(16)
    }
}

/// Counts up on its own while running (no updates needed); shows the frozen time while paused.
private struct TimerClock: View {
    let state: ReadingTimerAttributes.ContentState

    var body: some View {
        if state.isPaused {
            Text(Self.clock(state.elapsed()))
        } else {
            Text(state.runningSince, style: .timer)
        }
    }

    /// "4:05" or "1:02:03", the way `Text(_, style: .timer)` shows it.
    static func clock(_ seconds: Int) -> String {
        let h = seconds / 3600, m = (seconds % 3600) / 60, s = seconds % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}

/// Pause while running, Resume while paused. Runs in the app without opening it.
private struct TimerToggleButton: View {
    let state: ReadingTimerAttributes.ContentState

    var body: some View {
        Button(intent: ToggleReadingTimerIntent(pause: !state.isPaused)) {
            Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(WidgetTheme.bg)
                .frame(width: 44, height: 44)
                .background(Circle().fill(WidgetTheme.ink))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(state.isPaused ? "Resume" : "Pause")
    }
}
