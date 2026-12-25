import SwiftUI

/// Add or change the account password, so the next device needs no email code.
/// Shown after an email-code sign-in (as an offer) and from the account menu.
struct SetPasswordView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(\.dismiss) private var dismiss
    /// The offer after a code sign-in reads differently from changing a password on purpose.
    var isOffer = false

    @State private var password = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focused: Bool
    @Environment(\.colorScheme) private var scheme

    private static let minimumLength = 8

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text(isOffer ? "Add a password?" : (auth.hasPassword ? "Change password" : "Set a password"))
                    .font(Theme.display(28))
                    .foregroundStyle(Theme.ink)
                Text("Sign in faster next time, on any device.")
                    .foregroundStyle(Theme.inkMuted)
                if case .signedIn(_, let email) = auth.state, let email {
                    // Tells AutoFill which account the new password belongs to.
                    TextField("Email", text: .constant(email))
                        .textContentType(.username)
                        .disabled(true)
                        .foregroundStyle(Theme.inkMuted)
                        .glassField()
                }
                SecureField("New password (at least \(Self.minimumLength) characters)", text: $password, prompt: Theme.hintText(in: scheme).map { Text("New password (at least \(Self.minimumLength) characters)").foregroundStyle($0) })
                    .textContentType(.newPassword)
                    .focused($focused)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .glassField()
                if let error {
                    Text(error).font(.callout).foregroundStyle(Theme.danger)
                }
                Button(action: save) {
                    if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text("Save password") }
                }
                .buttonStyle(.pillWide)
                .disabled(isWorking || password.count < Self.minimumLength)
                Spacer()
            }
            .padding(24)
            .ambientBackground()
            .sheetCloseToolbarItem()
        }
        .sheetClose(isOffer ? "Not now" : "Cancel")
        .presentationDetents([.large])
        .onAppear { focused = true }
    }

    private func save() {
        guard password.count >= Self.minimumLength, !isWorking else { return }
        isWorking = true
        error = nil
        Task {
            do {
                try await auth.setPassword(password)
                dismiss()
            } catch {
                let text = error.localizedDescription.lowercased()
                if text.contains("same") {
                    dismiss()
                } else if text.contains("weak") {
                    self.error = "Pick a less common password."
                } else {
                    self.error = error.localizedDescription
                }
            }
            isWorking = false
        }
    }
}
