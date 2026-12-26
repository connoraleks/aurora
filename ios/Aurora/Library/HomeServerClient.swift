import Foundation

/// A home server's address and sign-in, as the Keychain keeps it.
struct HomeServerSignIn: Codable, Equatable {
    var address: URL
    var username: String
    /// Good for an hour.
    var accessToken: String
    /// Good for thirty days and for one use: each gives the next. Nil for a server too old to have them.
    var refreshToken: String?
}

enum HomeServerProblem: LocalizedError, Equatable {
    /// `unreached` is a first try: the address may be wrong, or iOS was told not to look.
    case notAnswering, unreached, notAudiobookshelf, wrongPassword, tooManyTries, untrusted, signedOut, noDownloads, gone, cannotOpen, troubled, notKept

    var errorDescription: String? {
        switch self {
        case .notAnswering: PlaceTrouble.notAnswering.explained(.homeServer)
        case .unreached: "Nothing answered at that address. Is the computer on, and are you on the same Wi-Fi? If you turned off Local Network for Book Worms, turn it on in the Settings app under Privacy & Security."
        case .notAudiobookshelf: "Something answered at that address, but it isn't an Audiobookshelf server. Check the address and the number after the colon."
        case .wrongPassword: "That username or password isn't right. Use the login you made on your own server, not your Book Worms one."
        case .tooManyTries: "Your server wants a break after that many tries. Wait a few minutes and try again."
        case .untrusted: "Your server's security certificate can't be checked, so nothing was sent to it. Use a certificate iOS trusts, or its address on your home network."
        case .signedOut: PlaceTrouble.signedOut.explained(.homeServer)
        case .noDownloads: "Your login on the server isn't allowed to download. Whoever runs it can change that under Users."
        case .gone: "Your server doesn't have this book any more."
        case .cannotOpen: "Your server has this book in a format Book Worms can't open."
        case .troubled: "Your home server had a problem of its own. Try again in a moment."
        case .notKept: "Your sign-in couldn't be saved on this device. Try again."
        }
    }

    /// What it says about the server as a whole, if anything.
    var trouble: PlaceTrouble? {
        switch self {
        case .notAnswering, .untrusted: .notAnswering
        case .signedOut: .signedOut
        default: nil
        }
    }

    /// A failed connection in these words. A canceled one stays what it is.
    static func from(_ error: Error) -> Error {
        guard let error = error as? URLError else { return error }
        switch error.code {
        case .cancelled: return CancellationError()
        case .appTransportSecurityRequiresSecureConnection: return ServerAddress.Problem.needsHTTPS
        case .serverCertificateUntrusted, .serverCertificateHasBadDate, .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid, .secureConnectionFailed: return HomeServerProblem.untrusted
        default: return HomeServerProblem.notAnswering
        }
    }
}

/// Talks to one Audiobookshelf server, and signs in again by itself when its hour is up.
@MainActor
final class HomeServerClient {
    private(set) var signIn: HomeServerSignIn
    private let transport: PlaceTransport
    /// Keeps a renewed sign-in. The old one stops working, so it is kept before it is used.
    private let keep: (HomeServerSignIn) -> Void
    private var renewing: Task<Void, Error>?

    init(signIn: HomeServerSignIn, transport: PlaceTransport, keep: @escaping (HomeServerSignIn) -> Void) {
        self.signIn = signIn
        self.transport = transport
        self.keep = keep
    }

    static func signIn(at address: URL, username: String, password: String, transport: PlaceTransport) async throws -> HomeServerSignIn {
        let data: Data, answer: HTTPURLResponse
        do {
            (data, answer) = try await reach { try await transport.data(for: Audiobookshelf.signIn(address, username: username, password: password)) }
        } catch HomeServerProblem.notAnswering {
            throw HomeServerProblem.unreached
        }
        switch answer.statusCode {
        case 200: break
        case 401: throw HomeServerProblem.wrongPassword
        case 429: throw HomeServerProblem.tooManyTries
        case 500...: throw HomeServerProblem.troubled
        default: throw HomeServerProblem.notAudiobookshelf
        }
        guard let user = (try? JSONDecoder().decode(Audiobookshelf.SignedIn.self, from: data))?.user,
              let token = user.accessToken ?? user.token else { throw HomeServerProblem.notAudiobookshelf }
        return HomeServerSignIn(address: address, username: user.username ?? username, accessToken: token, refreshToken: user.refreshToken)
    }

    private static func reach<T>(_ work: () async throws -> T) async throws -> T {
        do { return try await work() } catch { throw HomeServerProblem.from(error) }
    }

    // MARK: - Asking

    func ask<T: Decodable & Sendable>(_ type: T.Type, _ request: (URL) -> URLRequest) async throws -> T {
        let data = try await data(request)
        return try await Task.detached(priority: .userInitiated) {
            guard let value = try? JSONDecoder().decode(T.self, from: data) else { throw HomeServerProblem.notAudiobookshelf }
            return value
        }.value
    }

    func data(_ request: (URL) -> URLRequest) async throws -> Data {
        let asked = request(signIn.address)
        return try await signedIn(asked) { try await self.transport.data(for: $0) } answer: { $0.1 }.0
    }

    func download(_ request: (URL) -> URLRequest, to file: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let asked = request(signIn.address)
        _ = try await signedIn(asked) { try await self.transport.download($0, to: file, progress: progress) } answer: { $0 }
    }

    /// Sends a request with the sign-in, once more with a new one if the hour was up.
    private func signedIn<T>(_ request: URLRequest, send: (URLRequest) async throws -> T, answer: (T) -> HTTPURLResponse) async throws -> T {
        for isLast in [false, true] {
            let token = signIn.accessToken
            var request = request
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let got = try await Self.reach { try await send(request) }
            switch answer(got).statusCode {
            case 200 ..< 300: return got
            case 401 where !isLast: try await renew(after: token)
            case 401: throw HomeServerProblem.signedOut
            case 403: throw HomeServerProblem.noDownloads
            case 404: throw HomeServerProblem.gone
            case 429: throw HomeServerProblem.tooManyTries
            default: throw HomeServerProblem.troubled
            }
        }
        throw HomeServerProblem.signedOut
    }

    /// One at a time: a refresh token is good for one use, and several requests can find the hour
    /// up together.
    private func renew(after token: String) async throws {
        if let renewing { return try await renewing.value }
        // Renewed while this request was on its way.
        guard token == signIn.accessToken else { return }
        guard let refresh = signIn.refreshToken else { throw HomeServerProblem.signedOut }
        let task = Task { [transport, address = signIn.address] in
            let (data, answer) = try await Self.reach { try await transport.data(for: Audiobookshelf.renew(address, with: refresh)) }
            if answer.statusCode == 401 || answer.statusCode == 403 { throw HomeServerProblem.signedOut }
            guard answer.statusCode == 200, let user = (try? JSONDecoder().decode(Audiobookshelf.SignedIn.self, from: data))?.user,
                  let access = user.accessToken else { throw HomeServerProblem.troubled }
            var new = self.signIn
            new.accessToken = access
            new.refreshToken = user.refreshToken ?? refresh
            self.keep(new)
            self.signIn = new
        }
        renewing = task
        defer { renewing = nil }
        try await task.value
    }

    /// Ends this device's sign-in on the server, if it can be reached. Nothing depends on it.
    func signOut() async {
        _ = try? await transport.data(for: Audiobookshelf.signOut(signIn.address, with: signIn.refreshToken))
    }
}
