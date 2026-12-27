import Foundation

/// The address of a home server, as the reader typed it, made into one the app may use.
///
/// Servers at home rarely have a certificate, so plain http is allowed where the traffic stays at
/// home or inside a private network. Over the open internet it would send the password where
/// anyone on the way can read it, so there the address has to be https.
enum ServerAddress {
    enum Problem: LocalizedError, Equatable {
        case unreadable, needsHTTPS

        var errorDescription: String? {
            switch self {
            case .unreadable: "That doesn't look like an address. It's what you type in a browser to open your server, like 192.168.1.20:13378."
            case .needsHTTPS: "Over the internet your server's address has to start with https, or your password could be read on the way."
            }
        }
    }

    /// "192.168.1.20:13378" → http, "books.example.com" → https. Anything after the host stays
    /// (a server can live at "/audiobookshelf"), but not a page inside it ("/login").
    static func url(from typed: String) throws -> URL {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { throw Problem.unreadable }
        let named = text.range(of: "://").map { text[..<$0.lowerBound].lowercased() }
        if let named, named != "http", named != "https" { throw Problem.unreadable }
        if named == nil { text = "https://\(text)" }
        guard var parts = URLComponents(string: text), let host = parts.host, isHost(host), parts.user == nil, parts.password == nil else { throw Problem.unreadable }
        let isPrivate = isPrivate(host)
        if named == nil { parts.scheme = isPrivate ? "http" : "https" }
        parts.scheme = parts.scheme?.lowercased()
        guard parts.scheme == "https" || isPrivate else { throw Problem.needsHTTPS }
        parts.query = nil
        parts.fragment = nil
        var steps = parts.path.split(separator: "/").map(String.init)
        // Copied from a browser that had the server open.
        if let page = steps.firstIndex(where: { ["login", "library", "item", "config", "audiobook", "account"].contains($0) }) { steps = Array(steps[..<page]) }
        parts.path = steps.isEmpty ? "" : "/" + steps.joined(separator: "/")
        guard let url = parts.url else { throw Problem.unreadable }
        return url
    }

    /// "books.example.com", "192.168.1.20:13378": for the reader to recognize it by.
    static func shown(_ url: URL) -> String {
        let host = url.host ?? url.absoluteString
        return (host.contains(":") ? "[\(host)]" : host) + (url.port.map { ":\($0)" } ?? "") + url.path
    }

    private static func isHost(_ host: String) -> Bool {
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if bare.contains(":") { return true }
        guard !bare.isEmpty, !bare.hasPrefix("."), !bare.contains("..") else { return false }
        return bare.unicodeScalars.allSatisfy { CharacterSet.alphanumerics.contains($0) || "-._".unicodeScalars.contains($0) }
    }

    /// At home, or in a private network such as Tailscale's (which encrypts by itself). The names
    /// and ranges here are also the ones Info.plist's NSAppTransportSecurity lets the app reach over
    /// http (since iOS 17 it wants ranges of addresses spelled out too).
    static func isPrivate(_ host: String) -> Bool {
        let host = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]")).lowercased()
        if host.contains(":") {
            // IPv6: this device, link-local, and unique local addresses.
            return host == "::1" || host.hasPrefix("fe8") || host.hasPrefix("fe9") || host.hasPrefix("fea") || host.hasPrefix("feb")
                || host.hasPrefix("fc") || host.hasPrefix("fd")
        }
        let numbers = host.split(separator: ".", omittingEmptySubsequences: false).map { UInt8($0) }
        if numbers.count == 4, let a = numbers[0], let b = numbers[1], numbers[2] != nil, numbers[3] != nil {
            return a == 10 || a == 127 || (a == 172 && (16 ... 31).contains(b)) || (a == 192 && b == 168)
                || (a == 169 && b == 254) || (a == 100 && (64 ... 127).contains(b))
        }
        // "nas", which only a home's own router knows.
        guard host.contains(".") else { return !host.allSatisfy(\.isNumber) }
        return privateEndings.contains { host.hasSuffix(".\($0)") }
    }

    static let privateEndings = ["local", "lan", "home", "internal", "home.arpa", "ts.net"]
}
