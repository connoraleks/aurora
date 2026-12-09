import Foundation
import Observation
import Supabase

/// Signed-in state, driven by Supabase's auth events. Sign-in is the same 6-digit
/// email code the website uses, so one account works everywhere.
@MainActor
@Observable
final class AuthModel {
    enum State: Equatable {
        case loading
        case signedOut
        case signedIn(userId: UUID, email: String?)
    }

    private(set) var state: State = .loading
    let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    /// Follows auth events for the life of the app.
    func observe() async {
        for await (event, session) in client.auth.authStateChanges {
            switch event {
            case .initialSession, .signedIn, .tokenRefreshed, .userUpdated:
                if let session {
                    state = .signedIn(userId: session.user.id, email: session.user.email)
                } else {
                    state = .signedOut
                }
            case .signedOut, .userDeleted:
                state = .signedOut
            default:
                break
            }
        }
    }

    func sendCode(to email: String) async throws {
        try await client.auth.signInWithOTP(email: email, shouldCreateUser: true)
    }

    func verify(email: String, code: String) async throws {
        _ = try await client.auth.verifyOTP(email: email, token: code, type: .email)
    }

    func signOut() async {
        try? await client.auth.signOut()
        state = .signedOut
    }
}
