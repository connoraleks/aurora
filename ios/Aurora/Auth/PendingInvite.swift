import SwiftUI
import UIKit

/// A club invite link opened the app before you were signed in (or you pasted one): the
/// sign-in and "Make it yours" screens name the club, so a new person knows why they're there.
/// The link waits in `DeepLinks.pending`; once the tabs appear, Clubs opens its join sheet.
struct PendingInviteCard: View {
    let api: AuroraAPI
    /// What the line under the club's name says.
    var detail: String
    @Environment(DeepLinks.self) private var links
    @State private var preview: AuroraAPI.InvitePreview?

    private var code: String? {
        if case .join(let code) = links.pending { return code }
        return nil
    }

    var body: some View {
        Group {
            if let preview, code != nil {
                VStack(alignment: .leading, spacing: 6) {
                    Text("You're invited to join").font(.footnote).foregroundStyle(Theme.inkMuted)
                    Text(preview.clubName).font(Theme.display(26)).foregroundStyle(Theme.ink)
                    Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassPanel(padding: 16)
                .accessibilityElement(children: .combine)
            }
        }
        .task(id: code) {
            guard let code else { return preview = nil }
            preview = try? await api.previewInvite(code: code)
        }
    }
}

/// "Got an invite link? Paste invite": for people who tapped the App Store link on an invite
/// page (which copies the invite) and opened the app fresh, so the link itself never reached
/// the app. Shown only when the clipboard probably holds a link, checked without reading it
/// (no "Allow Paste" prompt); the system Paste button reads it only when tapped.
struct PasteInviteRow: View {
    @Environment(DeepLinks.self) private var links
    @Environment(\.scenePhase) private var scenePhase
    @State private var hasLink = false
    @State private var problem: String?

    private var waitingInvite: Bool {
        if case .join = links.pending { return true }
        return false
    }

    var body: some View {
        Group {
            if hasLink && !waitingInvite {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 12) {
                        Text("Got an invite link?").foregroundStyle(Theme.ink)
                        Spacer(minLength: 0)
                        PasteButton(payloadType: String.self) { strings in
                            Task { @MainActor in take(strings.first ?? "") }
                        }
                        .labelStyle(.titleAndIcon)
                        .buttonBorderShape(.capsule)
                        .tint(Theme.accent)
                        .accessibilityHint("Pastes a club invite link you copied")
                    }
                    if let problem {
                        Text(problem).font(.footnote).foregroundStyle(Theme.danger)
                    }
                }
                .glassPanel(padding: 14)
            }
        }
        .task(id: scenePhase) {
            // Back from Safari or Messages with a new link copied: look again.
            if scenePhase == .active { hasLink = await Self.clipboardHasLink() }
        }
    }

    private func take(_ text: String) {
        if let code = PendingInviteLink.code(in: text) {
            problem = nil
            links.pending = .join(code)
        } else {
            problem = "That isn't a Book Worms invite link. Copy the link from your invite and try again."
        }
    }

    private static func clipboardHasLink() async -> Bool {
        let board = UIPasteboard.general
        guard board.hasStrings || board.hasURLs else { return false }
        return await withCheckedContinuation { done in
            board.detectPatterns(for: [.probableWebURL]) { result in
                done.resume(returning: (try? result.get())?.contains(.probableWebURL) ?? false)
            }
        }
    }
}

/// Finds a club invite in pasted text.
enum PendingInviteLink {
    /// The code from a bookworms.live/join/CODE link anywhere in the text (chats add words around it).
    static func code(in text: String) -> String? {
        let words = text.split(whereSeparator: { $0.isWhitespace || $0 == "<" || $0 == ">" })
        for word in words {
            guard let url = URL(string: String(word)), case .join(let code)? = DeepLinks.webRoute(forInvite: url) else { continue }
            return code
        }
        return nil
    }
}
