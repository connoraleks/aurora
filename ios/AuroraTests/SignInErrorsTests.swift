import XCTest
@testable import Aurora

/// Sign-in errors say what went wrong at the step the person is on, in the same words as the
/// website (src/domain/auth.test.ts covers the web side).
final class SignInErrorsTests: XCTestCase {
    /// TestFlight report 2026-12-12: the email service refused to send the code.
    func testAFailedCodeEmailSaysTheEmailWasntSent() {
        XCTAssertEqual(SignInErrors.message(status: 500, code: "unexpected_failure", text: "Error sending magic link email", action: .sendCode),
                       SignInErrors.emailNotSent)
        XCTAssertEqual(SignInErrors.message(status: 500, code: "unexpected_failure", text: "Error sending confirmation email", action: .sendCode),
                       SignInErrors.emailNotSent)
        XCTAssertEqual(SignInErrors.message(status: 500, code: "unexpected_failure", text: "", action: .verifyCode),
                       SignInErrors.serverDown)
    }

    func testAMalformedAddressIsAnEmailProblemNotACodeProblem() {
        XCTAssertEqual(SignInErrors.message(status: 400, code: "validation_failed", text: "Unable to validate email address: invalid format", action: .sendCode),
                       SignInErrors.badEmail)
        XCTAssertEqual(SignInErrors.message(status: 400, code: "email_address_invalid", text: "", action: .sendCode),
                       SignInErrors.badEmail)
    }

    func testRateLimitsOfflineCodesAndPasswordsStayApart() {
        XCTAssertEqual(SignInErrors.message(status: 429, code: "over_email_send_rate_limit", text: "", action: .sendCode), SignInErrors.tooMany)
        XCTAssertEqual(SignInErrors.message(status: nil, code: "", text: "", action: .sendCode), SignInErrors.offline)
        XCTAssertEqual(SignInErrors.message(status: 403, code: "otp_expired", text: "Token has expired or is invalid", action: .verifyCode), SignInErrors.badCode)
        XCTAssertEqual(SignInErrors.message(status: 400, code: "invalid_credentials", text: "Invalid login credentials", action: .password), SignInErrors.badPassword)
        XCTAssertEqual(SignInErrors.message(for: URLError(.notConnectedToInternet), action: .sendCode), SignInErrors.offline)
    }

    /// Same addresses as the website's z.email() accepts and refuses.
    func testEmailCheckMatchesTheWebsite() {
        XCTAssertTrue(SignInErrors.isValidEmail("reader+club@example.com"))
        XCTAssertTrue(SignInErrors.isValidEmail("first.last@mail.example.co"))
        XCTAssertFalse(SignInErrors.isValidEmail("reader@example"))
        XCTAssertFalse(SignInErrors.isValidEmail("reader@@example.com"))
        XCTAssertFalse(SignInErrors.isValidEmail("reader @example.com"))
        XCTAssertFalse(SignInErrors.isValidEmail(".reader@example.com"))
    }
}
