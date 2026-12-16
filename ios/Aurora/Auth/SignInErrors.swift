import Foundation
import Supabase

/// Words for sign-in errors, matching the website (`authErrorMessage` in src/domain/auth.ts).
///
/// A TestFlight tester (2026-12-12) couldn't sign up with email: the email service refused to
/// send and the app showed Supabase's raw "Error sending magic link email". A mistyped address
/// also read as "That code didn't work". Each message now follows the step the person is on.
enum SignInErrors {
    enum Action: Sendable { case sendCode, verifyCode, password, other }

    static let offline = "Couldn't reach Book Worms. Try again in a moment."
    static let tooMany = "Too many tries. Wait a minute and try again."
    static let badEmail = "Enter a valid email address."
    static let emailNotSent = "We couldn't email your code just now. Try again in a few minutes."
    static let badCode = "That code didn't work. Check the latest email, or send a new one."
    static let badPassword = "That password isn't right. Try again, or email yourself a code."
    static let serverDown = "Something went wrong on our end. Try again in a moment."
    static let canceled = "Sign-in was canceled."

    /// The same check as the website's `z.email()`, so both refuse the same addresses before
    /// anything is sent.
    static func isValidEmail(_ address: String) -> Bool {
        address.range(of: #"^(?:[A-Za-z0-9_'+\-]+\.)*[A-Za-z0-9_'+\-]*[A-Za-z0-9_+-]@(?:[A-Za-z0-9][A-Za-z0-9\-]*\.)+[A-Za-z]{2,}$"#,
                      options: .regularExpression) != nil
    }

    /// `status` is nil when no answer came back from the server.
    static func message(status: Int?, code: String, text: String, action: Action) -> String {
        let lowered = text.lowercased()
        guard let status else { return offline }
        if status == 429 || code.hasPrefix("over_") { return tooMany }
        if code == "email_address_invalid" || (code == "validation_failed" && lowered.contains("email")) { return badEmail }
        if status >= 500 { return action == .sendCode ? emailNotSent : serverDown }
        switch action {
        case .verifyCode: return badCode
        case .password: return badPassword
        case .sendCode, .other: return text.isEmpty ? serverDown : text
        }
    }

    static func message(for error: Error, action: Action) -> String {
        if let lookup = error as? AuthModel.SignInLookupError { return lookup.localizedDescription }
        if let auth = error as? AuthError, case .api(let text, let code, _, let response) = auth {
            return message(status: response.statusCode, code: code.rawValue, text: text, action: action)
        }
        if error is URLError { return offline }
        let text = error.localizedDescription
        let lowered = text.lowercased()
        if lowered.contains("canceled") || lowered.contains("cancelled") { return canceled } // spelling-ok: matches either spelling in system errors
        return text
    }
}
