import SwiftUI

struct SignInView: View {
    @Environment(AuthModel.self) private var auth

    private enum Step: Equatable {
        case email
        case code(email: String)
    }

    @State private var step: Step = .email
    @State private var email = ""
    @State private var code = ""
    @State private var isWorking = false
    @State private var error: String?
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Circle().fill(Theme.aurora).frame(width: 28, height: 28)
                        Text("Book Worms").font(Theme.display(22)).foregroundStyle(Theme.ink)
                    }
                    (Text("Your books, your club, ") + Text("your pace.").italic().fontWeight(.regular))
                        .font(Theme.display(40))
                        .foregroundStyle(Theme.ink)
                    Text("Read any way you like. Keep up with your club without spoilers.")
                        .font(.title3)
                        .foregroundStyle(Theme.inkMuted)
                }
                .padding(.top, 72)

                switch step {
                case .email:
                    emailStep
                case .code(let address):
                    codeStep(address)
                }

                if let error {
                    Text(error)
                        .font(.callout)
                        .foregroundStyle(Theme.danger)
                        .accessibilityLabel("Error: \(error)")
                }
            }
            .padding(.horizontal, 24)
        }
        .background(AmbientBackground())
        .onAppear { focused = true }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in with the email you use for Book Worms. We'll send you a 6-digit code.")
                .foregroundStyle(Theme.ink)
            TextField("you@example.com", text: $email)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.send)
                .onSubmit(sendCode)
                .glassField()
            Button(action: sendCode) {
                if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text("Email me a code") }
            }
            .buttonStyle(.pillWide)
            .disabled(isWorking || !email.contains("@"))
        }
    }

    private func codeStep(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Enter the code we sent to **\(address)**.")
                .foregroundStyle(Theme.ink)
            TextField("123456", text: $code)
                .textContentType(.oneTimeCode)
                .keyboardType(.numberPad)
                .font(.system(.title2, design: .monospaced))
                .focused($focused)
                .glassField()
                .onChange(of: code) { _, value in
                    let digits = String(value.filter(\.isNumber).prefix(6))
                    if digits != value { code = digits }
                    if digits.count == 6 { verify(address) }
                }
            Button { verify(address) } label: {
                if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text("Sign in") }
            }
            .buttonStyle(.pillWide)
            .disabled(isWorking || code.count != 6)
            Button("Use a different email") {
                step = .email
                code = ""
                error = nil
            }
            .font(.callout)
            .foregroundStyle(Theme.inkMuted)
        }
    }

    private func sendCode() {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@"), !isWorking else { return }
        run {
            try await auth.sendCode(to: address)
            step = .code(email: address)
            focused = true
        }
    }

    private func verify(_ address: String) {
        guard code.count == 6, !isWorking else { return }
        run {
            try await auth.verify(email: address, code: code)
        } onError: {
            code = ""
        }
    }

    private func run(_ work: @escaping () async throws -> Void, onError: (() -> Void)? = nil) {
        isWorking = true
        error = nil
        Task {
            do {
                try await work()
            } catch {
                self.error = Self.message(for: error)
                onError?()
            }
            isWorking = false
        }
    }

    private static func message(for error: Error) -> String {
        let text = error.localizedDescription.lowercased()
        if text.contains("expired") || text.contains("invalid") {
            return "That code didn't work. Check the latest email, or send a new one."
        }
        if text.contains("rate") || text.contains("seconds") {
            return "Too many tries. Wait a minute and try again."
        }
        return error.localizedDescription
    }
}
