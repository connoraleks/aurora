import SwiftUI
import UIKit

/// A club invite link opened the app before you were signed in (or you pasted one): the
/// sign-in and "Set up your profile" screens name the club, so a new person knows why they're there.
/// The link waits in `DeepLinks.pending`; once the tabs appear, Clubs opens its join sheet.
/// The screen loads the preview with `.pendingInvitePreview` and shows this only once it has one,
/// so nothing takes up room (or stack spacing) before then.
struct PendingInviteCard: View {
    let preview: AuroraAPI.InvitePreview
    /// What the line under the club's name says.
    var detail: String

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            ClubEmblemView(look: preview.look, size: 56, decorative: true)
            VStack(alignment: .leading, spacing: 6) {
                Text("You're invited to join").font(.footnote).foregroundStyle(Theme.inkMuted)
                Text(preview.clubName).font(Theme.display(26)).foregroundStyle(Theme.ink)
                ClubMottoView(look: preview.look)
                Text(detail).font(.footnote).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassPanel(padding: 16)
        .accessibilityElement(children: .combine)
    }
}

/// Loads the club behind a waiting invite link into `preview` (nil when there's none, or the
/// code doesn't work). On a view that is always there: a `.task` on an empty view never runs.
private struct PendingInvitePreviewLoader: ViewModifier {
    let api: AuroraAPI
    @Binding var preview: AuroraAPI.InvitePreview?
    @Environment(DeepLinks.self) private var links

    private var code: String? {
        if case .join(let code) = links.pending { return code }
        return nil
    }

    func body(content: Content) -> some View {
        content.task(id: code) {
            guard let code else { return preview = nil }
            preview = try? await api.previewInvite(code: code)
        }
    }
}

extension View {
    func pendingInvitePreview(api: AuroraAPI, preview: Binding<AuroraAPI.InvitePreview?>) -> some View {
        modifier(PendingInvitePreviewLoader(api: api, preview: preview))
    }

    /// Keeps `hasLink` true while the clipboard probably holds a link (see PasteInviteRow).
    /// Looks again whenever the app comes back to the front, e.g. from Safari or Messages.
    func watchesClipboardForLink(_ hasLink: Binding<Bool>) -> some View {
        modifier(ClipboardLinkWatcher(hasLink: hasLink))
    }
}

private struct ClipboardLinkWatcher: ViewModifier {
    @Binding var hasLink: Bool
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: scenePhase) {
            if scenePhase == .active { hasLink = await Self.clipboardHasLink() }
        }
    }

    /// Asks only whether there's probably a web link, which doesn't read the clipboard, so
    /// there's no "Allow Paste" prompt.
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

/// "Got an invite link? Paste": for people who tapped the App Store link on an invite page
/// (which copies the invite) and opened the app fresh, so the link itself never reached the
/// app. The sign-in screen shows it while `watchesClipboardForLink` says a link is there and no
/// invite is waiting; the system Paste button reads the clipboard only when tapped.
struct PasteInviteRow: View {
    @Environment(DeepLinks.self) private var links
    @State private var problem: String?

    var body: some View {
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

    private func take(_ text: String) {
        if let code = PendingInviteLink.code(in: text) {
            problem = nil
            links.pending = .join(code)
        } else {
            problem = "That isn't a Book Worms invite link. Copy the link from your invite and try again."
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
