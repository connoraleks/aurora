import AuthenticationServices
import SwiftUI

struct SignInView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(\.colorScheme) private var colorScheme

    private enum Step: Equatable {
        case email
        case code(email: String)
    }

    @State private var step: Step = .email
    @State private var email = ""
    @State private var password = ""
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
        .task { await auth.loadProviders() }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Sign in with your password, or we'll email you a 6-digit code. New here? Use the code to create your account.")
                .foregroundStyle(Theme.ink)
            TextField("you@example.com", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.next)
                .glassField()
            SecureField("Password (leave blank for a code)", text: $password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(signIn)
                .glassField()
            Button(action: signIn) {
                if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text(password.isEmpty ? "Email me a code" : "Sign in") }
            }
            .buttonStyle(.pillWide)
            .disabled(isWorking || !email.contains("@"))
            if !password.isEmpty {
                Button("Email me a code instead", action: sendCode)
                    .font(.callout)
                    .foregroundStyle(Theme.inkMuted)
                    .disabled(isWorking || !email.contains("@"))
            }
            socialButtons
        }
    }

    @ViewBuilder private var socialButtons: some View {
        if auth.providers.apple || auth.providers.google {
            HStack(spacing: 12) {
                Rectangle().fill(Theme.line).frame(height: 1)
                Text("or").font(.footnote).foregroundStyle(Theme.inkFaint)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .padding(.vertical, 4)
            if auth.providers.apple {
                SignInWithAppleButton(.continue) { request in
                    auth.prepare(request)
                } onCompletion: { result in
                    if case .failure(let error as ASAuthorizationError) = result, error.code == .canceled { return }
                    run { try await auth.completeAppleSignIn(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 50)
                .clipShape(Capsule())
                .disabled(isWorking)
            }
            if auth.providers.google {
                Button {
                    run { try await auth.signInWithGoogle() }
                } label: {
                    Label("Continue with Google", systemImage: "globe")
                }
                .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                .disabled(isWorking)
            }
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

    private func signIn() {
        guard !password.isEmpty else { return sendCode() }
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@"), !isWorking else { return }
        run {
            try await auth.signIn(email: address, password: password)
        } onError: {
            password = ""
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
        if text.contains("invalid login") || text.contains("invalid_credentials") {
            return "That email and password don't match. No password yet? Leave it blank to get a code."
        }
        if text.contains("expired") || text.contains("invalid") {
            return "That code didn't work. Check the latest email, or send a new one."
        }
        if text.contains("canceled") || text.contains("cancelled") {
            return "Sign-in was cancelled."
        }
        if text.contains("rate") || text.contains("seconds") {
            return "Too many tries. Wait a minute and try again."
        }
        return error.localizedDescription
    }
}
