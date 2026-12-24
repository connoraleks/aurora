import Supabase
import SwiftUI
import UIKit

/// "Send feedback": a note straight to the people who make Book Worms (the operator inbox at
/// bookworms.live/reports). Mirrors the website's Settings → Help improve Book Worms and the
/// limits in src/domain/feedback.ts.
struct FeedbackView: View {
    let api: AuroraAPI
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isSending = false
    @State private var error: String?
    @State private var sent = false
    @FocusState private var focused: Bool

    static let maxLength = 2000

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Form {
            Group {
                Section {
                    TextEditor(text: $text)
                        .frame(minHeight: 160)
                        .focused($focused)
                        .onChange(of: text) { _, new in
                            if new.count > Self.maxLength { text = String(new.prefix(Self.maxLength)) }
                        }
                        .accessibilityLabel("Your feedback")
                } header: {
                    Text("What were you trying to do, and what happened?")
                } footer: {
                    Text("Something confusing, broken, or missing? It goes straight to the people who make Book Worms, with your app version and iPhone model so we can find the problem.")
                }
                if let error {
                    Section { Text(error).foregroundStyle(Theme.danger) }
                }
                if sent {
                    Section { Text("Thanks! We read every note.").foregroundStyle(Theme.success) }
                }
            }
            .themedRows()
        }
        .scrollContentBackground(.hidden)
        .ambientBackground()
        .navigationTitle("Send feedback")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button(isSending ? "Sending…" : "Send") { send() }
                    .disabled(trimmed.isEmpty || isSending)
            }
        }
        .onAppear { focused = true }
        .usageScreen("Send feedback")
    }

    private func send() {
        isSending = true
        error = nil
        Task {
            defer { isSending = false }
            do {
                try await api.sendFeedback(trimmed, screen: "Settings")
                text = ""
                sent = true
                try? await Task.sleep(for: .seconds(1.2))
                dismiss()
            } catch {
                self.error = "Couldn't send that. Try again, or email \(AppConfig.supportEmail)."
            }
        }
    }
}

extension AuroraAPI {
    /// In-app feedback: inserted as the signed-in reader; only operators can read it.
    func sendFeedback(_ body: String, screen: String?) async throws {
        struct New: Encodable {
            let body: String
            let platform: String
            let screen: String?
            let app_version: String?
            let device: String?
        }
        let info = Bundle.main.infoDictionary
        let version = (info?["CFBundleShortVersionString"] as? String).map { v in
            (info?["CFBundleVersion"] as? String).map { "\(v) (\($0))" } ?? v
        }
        let device = await MainActor.run {
            "\(UIDevice.current.model), iOS \(UIDevice.current.systemVersion)"
        }
        try await client
            .from("feedback")
            .insert(New(body: String(body.prefix(FeedbackView.maxLength)), platform: "ios", screen: screen, app_version: version, device: device), returning: .minimal)
            .execute()
        UsageStats.feedbackSent()
    }
}
