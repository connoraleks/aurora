import Foundation

/// The reader's Dropbox sign-in, as the Keychain keeps it. Dropbox never tells the app a password.
struct DropboxSignIn: Codable, Equatable {
    /// Good for about four hours.
    var accessToken: String
    /// Gives a new one each time, until the reader disconnects.
    var refreshToken: String
    /// Which account it is, to show.
    var email: String?
}

enum DropboxProblem: LocalizedError, Equatable {
    /// `refused`: signing in didn't finish.
    case notAnswering, refused, signedOut, busy, gone, troubled, notKept

    var errorDescription: String? {
        switch self {
        case .notAnswering: PlaceTrouble.notAnswering.explained(.dropbox)
        case .refused: "Dropbox didn't finish signing you in. Try again."
        case .signedOut: PlaceTrouble.signedOut.explained(.dropbox)
        case .busy: "Dropbox wants a break after that many books. Wait a few minutes and try again."
        case .gone: "This book isn't in your Dropbox any more."
        case .troubled: "Dropbox ran into a problem. Try again in a while."
        case .notKept: "Your sign-in couldn't be saved on this device. Try again."
        }
    }

    /// What it says about Dropbox as a whole, if anything.
    var trouble: PlaceTrouble? {
        switch self {
        case .notAnswering: .notAnswering
        case .signedOut: .signedOut
        default: nil
        }
    }

    /// A failed connection in these words. A canceled one stays what it is.
    static func from(_ error: Error) -> Error {
        guard let error = error as? URLError else { return error }
        return error.code == .cancelled ? CancellationError() : DropboxProblem.notAnswering
    }
}

/// Talks to Dropbox, and renews the sign-in by itself when its hours are up.
@MainActor
final class DropboxClient {
    private(set) var signIn: DropboxSignIn
    private let key: String
    private let transport: PlaceTransport
    private let keep: (DropboxSignIn) -> Void

    init(signIn: DropboxSignIn, key: String, transport: PlaceTransport, keep: @escaping (DropboxSignIn) -> Void) {
        self.signIn = signIn
        self.key = key
        self.transport = transport
        self.keep = keep
    }

    /// Ends a visit to Dropbox's page: the code it gave becomes a sign-in.
    static func signIn(with code: String, of visit: Dropbox.Visit, transport: PlaceTransport) async throws -> DropboxSignIn {
        // If only the answer was lost the code is used up, and it says so the second time.
        let (data, answer) = try await reach { try await send(Dropbox.exchange(code, of: visit), by: transport, connecting: true) }
        guard answer.statusCode < 500 else { throw DropboxProblem.troubled }
        guard answer.statusCode == 200, let tokens = try? JSONDecoder().decode(Dropbox.Tokens.self, from: data),
              let refresh = tokens.refresh else { throw DropboxProblem.refused }
        let client = DropboxClient(signIn: DropboxSignIn(accessToken: tokens.access, refreshToken: refresh), key: visit.key, transport: transport) { _ in }
        // Only to show whose it is.
        client.signIn.email = try? await client.ask(Dropbox.Account.self, Dropbox.account).email
        return client.signIn
    }

    private static func reach<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch { throw DropboxProblem.from(error) }
    }

    /// Sends a request, and again when the connection drops, as it can right after the reader comes
    /// back from Dropbox's page or changes networks. iOS repeats only plain GETs by itself, and
    /// everything here is a POST; none of it changes anything there. `connecting`: also when there
    /// seems to be no connection at all, which otherwise is said at once.
    private static func send(_ request: URLRequest, by transport: PlaceTransport, connecting: Bool = false) async throws -> (Data, HTTPURLResponse) {
        for pause in [0.4, 1.2] {
            do {
                return try await transport.data(for: request)
            } catch let error as URLError where passing.contains(error.code) || (connecting && error.code == .notConnectedToInternet) {
                try await Task.sleep(for: .seconds(pause))
            }
        }
        return try await transport.data(for: request)
    }

    private static let passing: Set<URLError.Code> = [.networkConnectionLost, .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed]

    // MARK: - Asking

    func ask<T: Decodable & Sendable>(_ type: T.Type, _ request: URLRequest) async throws -> T {
        let (data, _) = try await signedIn(request) { try await Self.send($0, by: self.transport) } answer: { ($0.1, $0.0) }
        return try await Task.detached(priority: .userInitiated) {
            guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw DropboxProblem.troubled }
            return value
        }.value
    }

    /// Everything in a folder and the folders in it. `""` is the app's own, which is empty when it
    /// isn't there: the reader deleted it, or Dropbox hasn't made it yet.
    func entries(in folder: String = "") async throws -> [Dropbox.Entry] {
        var listing: Dropbox.Listing
        do {
            listing = try await ask(Dropbox.Listing.self, Dropbox.list(folder))
        } catch DropboxProblem.gone where folder.isEmpty { return [] }
        var found = listing.entries.compactMap(\.value)
        // More pages than any reader has, so an answer that repeats itself can't keep this going.
        for _ in 0 ..< 100 {
            guard listing.hasMore == true, let cursor = listing.cursor else { break }
            listing = try await ask(Dropbox.Listing.self, Dropbox.more(cursor))
            found += listing.entries.compactMap(\.value)
        }
        return found
    }

    func download(_ id: String, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        _ = try await signedIn(Dropbox.file(id)) { try await self.transport.download($0, to: file, progress: progress) } answer: { ($0, nil) }
    }

    /// Sends a request with the sign-in, once more with a new one if its hours were up.
    private func signedIn<T>(_ request: URLRequest, send: (URLRequest) async throws -> T, answer: (T) -> (HTTPURLResponse, Data?)) async throws -> T {
        for isLast in [false, true] {
            let token = signIn.accessToken
            var request = request
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let got = try await Self.reach { try await send(request) }
            let (response, body) = answer(got)
            switch response.statusCode {
            case 200 ..< 300: return got
            case 401 where !isLast: try await renew(after: token)
            case 401: throw DropboxProblem.signedOut
            // A download says nothing more, and it is only asked for by an id Dropbox gave.
            case 409 where body.map(Dropbox.isGone) ?? true: throw DropboxProblem.gone
            case 429: throw DropboxProblem.busy
            default: throw DropboxProblem.troubled
            }
        }
        throw DropboxProblem.signedOut
    }

    private func renew(after token: String) async throws {
        // Renewed while this request was on its way.
        guard token == signIn.accessToken else { return }
        let (data, answer) = try await Self.reach { try await Self.send(Dropbox.renew(signIn.refreshToken, key: key), by: transport) }
        // The reader took the app out of their Dropbox settings, say.
        if answer.statusCode == 400 || answer.statusCode == 401 { throw DropboxProblem.signedOut }
        guard answer.statusCode == 200, let tokens = try? JSONDecoder().decode(Dropbox.Tokens.self, from: data) else { throw DropboxProblem.troubled }
        signIn.accessToken = tokens.access
        keep(signIn)
    }

    /// Ends this device's sign-in there, if Dropbox can be reached. Nothing depends on it.
    func signOut() async { _ = try? await ask(Nothing.self, Dropbox.signOut) }

    private struct Nothing: Decodable { init(from _: Decoder) {} }
}
