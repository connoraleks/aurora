import XCTest
@testable import Aurora

/// The email-first lookup tries twice, then fails loudly instead of guessing "code".
final class SignInLookupTests: XCTestCase {
    private actor Calls {
        private(set) var count = 0
        func next() -> Int {
            count += 1
            return count
        }
    }

    private struct Offline: Error {}

    func testReturnsTheMethodOnTheFirstTry() async throws {
        let calls = Calls()
        let method = try await AuthModel.lookUpSignInMethod {
            _ = await calls.next()
            return .password
        }
        XCTAssertEqual(method, .password)
        let count = await calls.count
        XCTAssertEqual(count, 1)
    }

    func testTriesOnceMoreAfterAFailure() async throws {
        let calls = Calls()
        let method = try await AuthModel.lookUpSignInMethod {
            if await calls.next() == 1 { throw Offline() }
            return .password
        }
        XCTAssertEqual(method, .password)
        let count = await calls.count
        XCTAssertEqual(count, 2)
    }

    func testThrowsInsteadOfGuessingACode() async {
        let calls = Calls()
        do {
            _ = try await AuthModel.lookUpSignInMethod {
                _ = await calls.next()
                throw Offline()
            }
            XCTFail("A lookup that keeps failing must not pick a method")
        } catch {
            XCTAssertTrue(error is AuthModel.SignInLookupError)
            XCTAssertEqual(error.localizedDescription, "Couldn't check that email. Try again in a moment.")
        }
        let count = await calls.count
        XCTAssertEqual(count, 2)
    }
}
