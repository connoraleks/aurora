import AVFoundation
import SwiftUI

/// "Listening to X?" on Home. iOS tells an app that some other app is playing audio, never what
/// it is, so this is a reminder rather than a log: when audio is playing as you open Book Worms
/// and you have an audiobook going, Home offers to update your place.
enum ListeningNudge {
    /// Whether another app (Audible, a podcast, music) is playing right now.
    static var otherAudioPlaying: Bool {
        #if DEBUG
        if Showcase.listening { return true }
        #endif
        return AVAudioSession.sharedInstance().isOtherAudioPlaying
    }

    /// On unless "Don't show again" (or the switch in Settings → Reading) turned it off. Kept on
    /// this device, like the audio it notices.
    static let enabledKey = "home.listeningNudge.enabled"

    /// The audiobook to ask about: the one you were in most recently, unless you logged it in
    /// the last 15 minutes (a Shortcuts automation may already have) or hid the card.
    /// Never when the card is switched off (`enabled`).
    static func entry(
        reading: [ShelfEntry], otherAudioPlaying: Bool, enabled: Bool, hiddenUntil: Date, now: Date = Date()
    ) -> ShelfEntry? {
        guard enabled, otherAudioPlaying, now >= hiddenUntil else { return nil }
        guard let book = reading.first(where: { $0.format == "audiobook" }) else { return nil }
        if let last = book.lastActiveAt.flatMap(ISO8601.parse), now.timeIntervalSince(last) < 15 * 60 { return nil }
        return book
    }

    /// "Not now" hides the card for the rest of this listening session.
    static let hideFor: TimeInterval = 6 * 3600
}

struct ListeningNudgeCard: View {
    let entry: ShelfEntry
    var onUpdate: () -> Void
    var onAutomate: () -> Void
    var onHide: () -> Void
    /// "Don't show again": off until it's switched back on in Settings.
    var onTurnOff: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: "headphones")
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Listening to \(entry.book.title)?")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Something's playing. Update your place while it's on screen in your player.")
                        .font(.footnote)
                        .foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Button(action: onHide) {
                    Image(systemName: "xmark")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Theme.inkFaint)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .padding(.top, -12)
                .padding(.trailing, -12)
                .accessibilityLabel("Not now")
            }
            // One row where it fits, two on a narrow phone, and a column with large text, where
            // the words can wrap instead of running off the card.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) { updateButton; automateButton; turnOffButton }
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 14) { updateButton; automateButton }
                    turnOffButton
                }
                VStack(alignment: .leading, spacing: 4) { updateButton; automateButton; turnOffButton }
            }
        }
        .glassPanel(padding: 16)
    }

    private var updateButton: some View {
        Button("Update my place", action: onUpdate).buttonStyle(.smallPill)
    }

    private var automateButton: some View {
        textButton("Log it automatically", color: Theme.accent, action: onAutomate)
    }

    private var turnOffButton: some View {
        textButton("Don't show again", color: Theme.inkMuted, action: onTurnOff)
    }

    private func textButton(_ title: String, color: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote.weight(.medium))
                .foregroundStyle(color)
                .multilineTextAlignment(.leading)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
    }
}
