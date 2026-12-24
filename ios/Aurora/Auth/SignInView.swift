import AuthenticationServices
import SwiftUI

/// Email first, like most apps: Apple/Google or an email; then a password if the account has
/// one, otherwise a 6-digit code (which also creates new accounts).
struct SignInView: View {
    /// Names the club when an invite link opened the app (PendingInviteCard).
    let api: AuroraAPI
    @Environment(AuthModel.self) private var auth
    @Environment(DeepLinks.self) private var links
    @Environment(\.colorScheme) private var colorScheme
    /// The club an invite link (opened or pasted) is joining.
    @State private var invite: AuroraAPI.InvitePreview?
    /// The clipboard probably holds a link: offer to paste it as an invite.
    @State private var clipboardHasLink = false

    private var inviteWaiting: Bool {
        if case .join = links.pending { return true }
        return false
    }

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
    /// The field being typed in. Each field takes the cursor as it appears: with one yes or no
    /// for all three, the keyboard closed with the old field at every step.
    @FocusState private var focused: Field?
    private enum Field { case email, password, code }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                HStack(spacing: 10) {
                    Circle().fill(Theme.brandAurora).frame(width: 28, height: 28)
                    Text("Book Worms").font(Theme.display(22, upTo: .extraExtraExtraLarge)).foregroundStyle(Theme.ink)
                }
                .padding(.top, 72)

                // An invite link opened the app (or was pasted): which club you're joining.
                // Otherwise, installed from an invite page (which copied the link): paste it.
                // Up here, above the email field, so the keyboard doesn't cover it.
                if let invite, inviteWaiting {
                    PendingInviteCard(preview: invite, detail: "Sign in or create an account. Then you'll join.")
                } else if clipboardHasLink && !inviteWaiting && step == .email {
                    PasteInviteRow()
                }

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
            .settles(on: step)
        }
        .ambientBackground()
        // Dragging the page down pulls the keyboard with it; tapping off the field puts it
        // away too (KeyboardDismissal, app-wide), so it can't sit on top of Continue.
        .scrollDismissesKeyboard(.interactively)
        // Usage stats count nobody who is signed out: this is only for crash reports.
        .usageScreen("Sign in")
        .task { await auth.loadProviders() }
        .pendingInvitePreview(api: api, preview: $invite)
        .watchesClipboardForLink($clipboardHasLink)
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
                .focused($focused, equals: .email)
                .onAppear { focused = .email }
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
                    run(.other) { try await auth.completeAppleSignIn(result) }
                }
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: 50)
                .clipShape(Capsule())
                .disabled(isWorking)
            }
            if auth.providers.google {
                Button {
                    run(.other) { try await auth.signInWithGoogle() }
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
                .focused($focused, equals: .password)
                .onAppear { focused = .password }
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
                .focused($focused, equals: .code)
                .onAppear { focused = .code }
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
        // Same check as the website, so a typo is called a typo instead of reaching Supabase.
        guard SignInErrors.isValidEmail(address) else {
            error = SignInErrors.badEmail
            return
        }
        KeyboardDismissal.keepOpen()
        run(.sendCode) {
            // A failed lookup shows an error and sends nothing. Falling back to a code here
            // emailed one to people who have a password.
            switch try await auth.signInMethod(for: address) {
            case .password:
                step = .password(email: address)
            case .code:
                try await auth.sendCode(to: address)
                step = .code(email: address)
            }
        }
    }

    private func signIn(_ address: String) {
        guard !password.isEmpty, !isWorking else { return }
        KeyboardDismissal.keepOpen()
        run(.password) {
            try await auth.signIn(email: address, password: password)
        } onError: {
            password = ""
        }
    }

    private func sendCode(to address: String) {
        guard !isWorking else { return }
        KeyboardDismissal.keepOpen()
        run(.sendCode) {
            try await auth.sendCode(to: address)
            code = ""
            step = .code(email: address)
            focused = .code
        }
    }

    private func verify(_ address: String) {
        guard code.count == 6, !isWorking else { return }
        KeyboardDismissal.keepOpen()
        run(.verifyCode) {
            try await auth.verify(email: address, code: code)
        } onError: {
            code = ""
        }
    }

    private func run(_ action: SignInErrors.Action, _ work: @escaping () async throws -> Void, onError: (() -> Void)? = nil) {
        isWorking = true
        error = nil
        Task {
            do {
                try await work()
            } catch {
                self.error = SignInErrors.message(for: error, action: action)
                onError?()
            }
            isWorking = false
        }
    }
}
