import AuthenticationServices
import SwiftUI

/// Email first, like most apps: Apple/Google or an email; then a password if the account has
/// one, otherwise a 6-digit code (which also creates new accounts).
struct SignInView: View {
    @Environment(AuthModel.self) private var auth
    @Environment(\.colorScheme) private var colorScheme

    private enum Step: Equatable {
        case email
        case password(email: String)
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
                HStack(spacing: 10) {
                    Circle().fill(Theme.brandAurora).frame(width: 28, height: 28)
                    Text("Book Worms").font(Theme.display(22, upTo: .extraExtraExtraLarge)).foregroundStyle(Theme.ink)
                }
                .padding(.top, 72)

                header

                switch step {
                case .email:
                    emailStep
                case .password(let address):
                    passwordStep(address)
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
            // A sign-in form, not a page of cards: on iPad the buttons and field stretched the
            // whole 13-inch width. Phones are narrower than the cap, so nothing changes there.
            .readableColumn(WideLayout.formWidth)
            .animation(.snappy, value: step)
        }
        .ambientBackground()
        // Dragging the page down pulls the keyboard with it; tapping off the field puts it
        // away too (KeyboardDismissal, app-wide), so it can't sit on top of Continue.
        .scrollDismissesKeyboard(.interactively)
        .onAppear { focused = true }
        .task { await auth.loadProviders() }
    }

    // MARK: Header

    @ViewBuilder private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            switch step {
            case .email:
                title("Welcome in")
                Text("Sign in or create an account.").foregroundStyle(Theme.inkMuted)
            case .password(let address):
                title("Welcome back")
                emailLine(address)
            case .code(let address):
                title("Check your email")
                Text("We sent a 6-digit code to \(address).").foregroundStyle(Theme.inkMuted)
                changeEmailButton
            }
        }
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.display(36)).foregroundStyle(Theme.ink)
    }

    private func emailLine(_ address: String) -> some View {
        HStack(spacing: 6) {
            Text(address).foregroundStyle(Theme.inkMuted)
            changeEmailButton
        }
    }

    private var changeEmailButton: some View {
        Button("Change") {
            step = .email
            password = ""
            code = ""
            error = nil
            focused = true
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(Theme.ink)
    }

    // MARK: Steps

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            socialButtons
            TextField("Email", text: $email)
                .textContentType(.username)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused)
                .submitLabel(.continue)
                .onSubmit(continueWithEmail)
                .glassField()
            Button(action: continueWithEmail) {
                if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text("Continue") }
            }
            .buttonStyle(.pillWide)
            .disabled(isWorking || !email.contains("@"))
            // App Store guideline 1.2: people agree to the terms (no abusive content) before posting.
            Text("By continuing you agree to the [Terms of Use](https://bookworms.live/terms) and [Privacy Policy](https://bookworms.live/privacy). No abusive or objectionable content.")
                .font(.footnote)
                .foregroundStyle(Theme.inkMuted)
                .tint(Theme.ink)
        }
    }

    @ViewBuilder private var socialButtons: some View {
        if auth.providers.apple || auth.providers.google {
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
                    HStack(spacing: 10) {
                        Image("GoogleLogo").resizable().scaledToFit().frame(width: 20, height: 20)
                        Text("Continue with Google")
                    }
                }
                .buttonStyle(PillButtonStyle(kind: .secondary, fullWidth: true))
                .disabled(isWorking)
            }
            HStack(spacing: 12) {
                Rectangle().fill(Theme.line).frame(height: 1)
                Text("or").font(.footnote).foregroundStyle(Theme.inkFaint)
                Rectangle().fill(Theme.line).frame(height: 1)
            }
            .padding(.vertical, 4)
        }
    }

    private func passwordStep(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            // Lets AutoFill match the saved login.
            TextField("Email", text: .constant(address))
                .textContentType(.username)
                .frame(height: 0)
                .opacity(0)
                .accessibilityHidden(true)
            SecureField("Password", text: $password)
                .textContentType(.password)
                .focused($focused)
                .submitLabel(.go)
                .onSubmit { signIn(address) }
                .glassField()
            Button { signIn(address) } label: {
                if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text("Sign in") }
            }
            .buttonStyle(.pillWide)
            .disabled(isWorking || password.isEmpty)
            Button("Forgot it? Email me a code") { sendCode(to: address) }
                .font(.callout)
                .foregroundStyle(Theme.inkMuted)
                .disabled(isWorking)
        }
    }

    private func codeStep(_ address: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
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
                if isWorking { ProgressView().tint(Theme.primaryInk) } else { Text("Continue") }
            }
            .buttonStyle(.pillWide)
            .disabled(isWorking || code.count != 6)
            Button("Send a new code") { sendCode(to: address) }
                .font(.callout)
                .foregroundStyle(Theme.inkMuted)
                .disabled(isWorking)
        }
    }

    // MARK: Actions

    // Each step's button keeps the keyboard (KeyboardDismissal.keepOpen): the next field, or
    // the same one after a wrong password or code, is about to be typed in.

    private func continueWithEmail() {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard address.contains("@"), !isWorking else { return }
        KeyboardDismissal.keepOpen()
        run {
            // A failed lookup shows an error and sends nothing. Falling back to a code here
            // emailed one to people who have a password.
            switch try await auth.signInMethod(for: address) {
            case .password:
                step = .password(email: address)
            case .code:
                try await auth.sendCode(to: address)
                step = .code(email: address)
            }
            focused = true
        }
    }

    private func signIn(_ address: String) {
        guard !password.isEmpty, !isWorking else { return }
        KeyboardDismissal.keepOpen()
        run {
            try await auth.signIn(email: address, password: password)
        } onError: {
            password = ""
        }
    }

    private func sendCode(to address: String) {
        guard !isWorking else { return }
        KeyboardDismissal.keepOpen()
        run {
            try await auth.sendCode(to: address)
            code = ""
            step = .code(email: address)
            focused = true
        }
    }

    private func verify(_ address: String) {
        guard code.count == 6, !isWorking else { return }
        KeyboardDismissal.keepOpen()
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
        if let lookup = error as? AuthModel.SignInLookupError { return lookup.localizedDescription }
        let text = error.localizedDescription.lowercased()
        if text.contains("invalid login") || text.contains("invalid_credentials") {
            return "That password isn't right. Try again, or email yourself a code."
        }
        if text.contains("expired") || text.contains("invalid") {
            return "That code didn't work. Check the latest email, or send a new one."
        }
        if text.contains("rate") || text.contains("seconds") {
            return "Too many tries. Wait a minute and try again."
        }
        if text.contains("canceled") || text.contains("cancelled") { // spelling-ok: matches either spelling in system errors
            return "Sign-in was canceled."
        }
        return error.localizedDescription
    }
}
