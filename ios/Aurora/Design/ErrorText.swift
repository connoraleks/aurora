import Foundation

/// What to tell the reader when something failed, in the app's words.
///
/// The system's own sentences are written for developers ("The data couldn't be read because
/// it isn't in the correct format."), so a failure is shown through here instead of
/// `error.localizedDescription`.
enum ErrorText {
    static let offline = "You're offline. Check your connection and try again."
    static let unreachable = "Book Worms couldn't be reached. Try again in a moment."
    static let ourEnd = "Something went wrong on our end. Try again in a moment."

    /// Why it failed: our own message when the error carries one, whether it was the
    /// connection, and otherwise what the error says about itself.
    /// `unknown` stands in for an error that isn't ours and isn't the connection, where the
    /// caller has no sentence of its own to put in front of it.
    ///
    /// Being the one place a failure becomes words, it is also where one is reported
    /// (`CrashReports.report`: its type and code, never this text).
    static func reason(_ error: Error, unknown: String? = nil) -> String {
        CrashReports.report(error)
        if let social = error as? SocialError, let text = social.errorDescription { return text }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed, .internationalRoamingOff:
                return offline
            case .timedOut, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .secureConnectionFailed:
                return unreachable
            default:
                break
            }
        }
        if error is DecodingError { return ourEnd }
        return unknown ?? error.localizedDescription
    }

    /// An alert's two lines from one message. The first sentence becomes the title when it is
    /// short, so an alert reads "Couldn't save the goal" / "Try again." and not
    /// "Couldn't do that" / "Couldn't save the goal. Try again."
    static func alert(_ message: String, fallbackTitle: String = "Couldn't do that") -> (title: String, message: String) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let stop = text.range(of: ". ") else {
            // One sentence: it is the title, without its full stop.
            let single = text.hasSuffix(".") ? String(text.dropLast()) : text
            return single.isEmpty || single.count > maxTitle ? (fallbackTitle, text) : (single, "")
        }
        let first = String(text[..<stop.lowerBound])
        let rest = String(text[stop.upperBound...]).trimmingCharacters(in: .whitespaces)
        return first.count > maxTitle ? (fallbackTitle, text) : (first, rest)
    }

    /// Past this a first sentence is too long for an alert's bold line.
    static let maxTitle = 60
}
