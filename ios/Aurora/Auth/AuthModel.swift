import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Supabase

/// Signed-in state, driven by Supabase's auth events. Accounts are the same as on the website:
/// email + password, a 6-digit email code, or Apple/Google once those are switched on.
///
/// supabase-swift keeps the session in the Keychain and refreshes it, so the app stays signed in
/// across launches and reinstalls until "Sign out".
@MainActor
@Observable
final class AuthModel {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(userId: UUID, email: String?)
    }

    struct Providers: Equatable, Decodable {
        var apple = false
        var google = false

        init() {}

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            apple = try container.decodeIfPresent(Bool.self, forKey: .apple) ?? false
            google = try container.decodeIfPresent(Bool.self, forKey: .google) ?? false
        }

        private enum CodingKeys: String, CodingKey { case apple, google }
    }

    private(set) var state: State = .loading
    /// Whether this account has a password (recorded in user metadata when one is set).
    private(set) var hasPassword = false
    /// Which social sign-ins the Supabase project has switched on.
    private(set) var providers = Providers()
    /// Set after an email-code sign-in on an account without a password, to offer one.
    var offersPasswordSetup = false

    let client: SupabaseClient
    private var appleNonce: String?

    init(client: SupabaseClient) {
        self.client = client
    }

    /// Follows auth events for the life of the app.
    func observe() async {
        for await (event, session) in client.auth.authStateChanges {
            switch event {
            case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                // Widget + buttons save with the current access token.
                WidgetSync.storeAuth(session)
                if let session {
                    state = .signedIn(userId: session.user.id, email: session.user.email)
                    UsageStats.setUser(session.user.id, createdAt: session.user.createdAt)
                    hasPassword = session.user.userMetadata["has_password"] == .bool(true)
                } else {
                    state = .signedOut
                    UsageStats.setUser(nil)
                }
            case .signedOut, .userDeleted:
                WidgetSync.storeAuth(nil)
                state = .signedOut
                UsageStats.setUser(nil)
                hasPassword = false
            default:
                break
            }
        }
    }

    // MARK: Email

    enum SignInMethod: Sendable { case password, code }

    /// Email-first sign-in: accounts with a password get a password box; new and passwordless
    /// accounts are emailed a code (which also creates the account).
    ///
    /// Throws `SignInLookupError` when the lookup fails twice. The caller shows that instead of
    /// guessing "code", which emailed a code to people who have a password.
    func signInMethod(for email: String) async throws -> SignInMethod {
        try await Self.lookUpSignInMethod { [client] in
            let method: String = try await client.rpc("sign_in_method", params: ["p_email": email]).execute().value
            return method == "password" ? .password : .code
        }
    }

    /// The lookup failed on both tries, so we don't know whether to ask for a password or a code.
    struct SignInLookupError: LocalizedError, Equatable {
        var errorDescription: String? { "Couldn't check that email. Try again in a moment." }
    }

    /// Runs the lookup, trying once more if it fails.
    nonisolated static func lookUpSignInMethod(
        _ lookup: @Sendable () async throws -> SignInMethod
    ) async throws -> SignInMethod {
        do {
            return try await lookup()
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            do {
                return try await lookup()
            } catch {
                throw SignInLookupError()
            }
        }
    }

    func signIn(email: String, password: String) async throws {
        _ = try await client.auth.signIn(email: email, password: password)
    }

    func sendCode(to email: String) async throws {
        try await client.auth.signInWithOTP(email: email, shouldCreateUser: true)
    }

    func verify(email: String, code: String) async throws {
        _ = try await client.auth.verifyOTP(email: email, token: code, type: .email)
        let user = try? await client.auth.session.user
        offersPasswordSetup = user != nil && user?.userMetadata["has_password"] != .bool(true)
    }

    func setPassword(_ password: String) async throws {
        let user = try await client.auth.update(user: UserAttributes(password: password, data: ["has_password": .bool(true)]))
        hasPassword = user.userMetadata["has_password"] == .bool(true)
    }

    // MARK: Apple and Google

    /// Asks Supabase which providers are on, so their buttons appear without an app update.
    func loadProviders() async {
        guard let url = AppConfig.supabaseURL?.appending(path: "auth/v1/settings"), let key = AppConfig.supabaseKey else { return }
        var request = URLRequest(url: url, timeoutInterval: 5)
        request.setValue(key, forHTTPHeaderField: "apikey")
        struct Settings: Decodable { let external: Providers }
        guard let (data, _) = try? await URLSession.shared.data(for: request),
              let settings = try? JSONDecoder().decode(Settings.self, from: data) else { return }
        providers = settings.external
    }

    /// Fills in the Sign in with Apple request. Apple gets a hash of the nonce; Supabase checks the original.
    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        appleNonce = nonce
        request.requestedScopes = [.email, .fullName]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func completeAppleSignIn(_ result: Result<ASAuthorization, Error>) async throws {
        let authorization = try result.get()
        guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
              let tokenData = credential.identityToken,
              let idToken = String(data: tokenData, encoding: .utf8),
              let nonce = appleNonce
        else { throw AuthModelError.appleSignInFailed }
        appleNonce = nil
        _ = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce))

        // Apple shares the name only the first time; keep it for the profile.
        if let name = credential.fullName, let given = name.givenName {
            let full = [given, name.familyName].compactMap { $0 }.joined(separator: " ")
            _ = try? await client.auth.update(user: UserAttributes(data: ["full_name": .string(full)]))
        }
    }

    /// Google runs in a secure web sheet and returns to aurora://auth-callback.
    func signInWithGoogle() async throws {
        _ = try await client.auth.signInWithOAuth(provider: .google, redirectTo: URL(string: "aurora://auth-callback"))
    }

    func signOut() async {
        // While still signed in: this phone stops getting the old account's pushes.
        await PushRegistration.shared.signOut()
        try? await client.auth.signOut()
        ShelfModel.clearSnapshots()
        PersonPageCache.clear()
        AppThemeStore.shared.clear()
        TabAvatar.shared.forget()
        WidgetSync.storeAuth(nil)
        state = .signedOut
        hasPassword = false
    }

    private static func randomNonce(length: Int = 32) -> String {
        let characters = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in characters.randomElement(using: &generator)! })
    }
}

enum AuthModelError: LocalizedError {
    case appleSignInFailed

    var errorDescription: String? { "Sign in with Apple didn't finish. Try again." }
}
