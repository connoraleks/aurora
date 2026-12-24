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
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            // "Not now" is a word beside "Don't show again" rather than a ✕ in the corner: the
            // two ways out sit together, each under a button.
            CardChoices(
                primary: .init(title: "Update my place", action: onUpdate),
                secondary: .init(title: "Log it automatically", action: onAutomate),
                dismissals: (.init(title: "Not now", action: onHide), .init(title: "Don't show again", action: onTurnOff))
            )
        }
        // The last row's 44pt tap areas already leave room under their words.
        .padding(.bottom, -8)
        .glassPanel(padding: 16)
    }
}
