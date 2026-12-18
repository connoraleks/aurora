import Foundation
import Supabase

/// The signed-in reader's access token for saving from the share sheet.
///
/// The app keeps its Supabase session in the keychain, in the app's own keychain group, which
/// this extension may read too (AuroraShare.entitlements). Reading it with the same Supabase
/// client settings gives a current token, refreshed if it ran out, and a refresh is written
/// back to the same place, so the app carries on with it. That way a screenshot shared hours
/// after the app last ran still reaches the account at once, which the widgets' short-lived
/// token (`WidgetAuth`) alone can't do.
enum ShareSession {
    static func freshAuth() async -> WidgetAuth? {
        guard let host = info("AuroraSupabaseHost"), let key = info("AuroraSupabaseKey") else { return nil }
        let scheme = host.hasPrefix("127.0.0.1") || host.hasPrefix("localhost") ? "http" : "https"
        guard let url = URL(string: "\(scheme)://\(host)") else { return nil }
        let client = SupabaseClient(
            supabaseURL: url,
            supabaseKey: key,
            options: SupabaseClientOptions(
                auth: .init(
                    storage: KeychainLocalStorage(accessGroup: info("AuroraKeychainGroup")),
                    // Refresh only when asked (below): the extension lives for seconds.
                    autoRefreshToken: false,
                    emitLocalSessionAsInitialSession: true
                )
            )
        )
        guard let session = try? await client.auth.session else { return nil }
        let auth = WidgetAuth(url: url, key: key, token: session.accessToken, expiresAt: Date(timeIntervalSince1970: session.expiresAt))
        // The widgets can use the fresher token too.
        WidgetStore.writeAuth(auth)
        return auth
    }

    private static func info(_ key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.hasPrefix("$(") ? nil : trimmed
    }
}
