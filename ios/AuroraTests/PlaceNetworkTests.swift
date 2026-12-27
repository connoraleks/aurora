import Network
import XCTest
@testable import Aurora

/// The real connection to a home server, against a small web server on this Mac: what iOS lets
/// through over plain http, and downloads in the background session.
final class PlaceNetworkTests: XCTestCase {
    /// Whether iOS itself refuses the address, before anything is sent. It does so at once, but a
    /// busy Mac can take seconds to get to it, so an address it should refuse gets a longer wait.
    private func isRefused(_ address: String, waiting seconds: TimeInterval) async -> Bool {
        var request = URLRequest(url: URL(string: address)!)
        request.timeoutInterval = seconds
        do {
            _ = try await PlaceNetwork.shared.data(for: request)
            return false
        } catch {
            return (error as? URLError)?.code == .appTransportSecurityRequiresSecureConnection
        }
    }

    func testPlainHTTPIsForHomeAndPrivateNetworksOnly() async {
        let home = ["192.168.255.254", "10.255.255.254", "172.31.255.254", "169.254.1.1", "100.127.255.254", "127.0.0.1", "[fd00::1]", "nas",
                    "box.tail1234.ts.net"] + ServerAddress.privateEndings.map { "nas.\($0)" }
        let away = ["example.com", "books.example.com"]
        for host in home { XCTAssertTrue(ServerAddress.isPrivate(host), host) }
        for host in away { XCTAssertFalse(ServerAddress.isPrivate(host), host) }
        let refused = await withTaskGroup(of: (String, Bool).self) { group in
            for host in home { group.addTask { (host, await self.isRefused("http://\(host):9/", waiting: 1.5)) } }
            for host in away { group.addTask { (host, await self.isRefused("http://\(host):9/", waiting: 30)) } }
            return await group.reduce(into: Set<String>()) { if $1.1 { $0.insert($1.0) } }
        }
        XCTAssertEqual(refused, Set(away), "iOS and ServerAddress should refuse the same")
    }

    func testAskingAndDownloading() async throws {
        let body = Data((0 ..< 3_000_000).map { UInt8(truncatingIfNeeded: $0) })
        let server = try SmallServer { path in path == "/book" ? (200, body) : path == "/no" ? (403, Data("no".utf8)) : (200, Data("hello".utf8)) }
        let base = try await server.start()
        defer { server.stop() }

        let (data, answer) = try await PlaceNetwork.shared.data(for: URLRequest(url: base.appendingPathComponent("hi")))
        XCTAssertEqual(answer.statusCode, 200)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "hello")

        let folder = try PlaceFiles.holding(for: "network-test")
        defer { PlaceFiles.clear("network-test") }
        let file = folder.appendingPathComponent("0001.m4b")
        let done = try await PlaceNetwork.shared.download(URLRequest(url: base.appendingPathComponent("book")), to: file) { _ in }
        XCTAssertEqual(done.statusCode, 200)
        XCTAssertEqual(try Data(contentsOf: file), body)

        let refused = folder.appendingPathComponent("0002.m4b")
        let no = try await PlaceNetwork.shared.download(URLRequest(url: base.appendingPathComponent("no")), to: refused) { _ in }
        XCTAssertEqual(no.statusCode, 403)
        XCTAssertFalse(FileManager.default.fileExists(atPath: refused.path))
    }
}

/// Answers GET requests, one per connection.
private final class SmallServer: @unchecked Sendable {
    private let listener: NWListener
    private let answer: @Sendable (String) -> (Int, Data)
    private let queue = DispatchQueue(label: "small-server")

    init(answer: @escaping @Sendable (String) -> (Int, Data)) throws {
        listener = try NWListener(using: .tcp)
        self.answer = answer
    }

    func start() async throws -> URL {
        listener.newConnectionHandler = { [weak self] in self?.serve($0) }
        try await withCheckedThrowingContinuation { (ready: CheckedContinuation<Void, Error>) in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready: listener.stateUpdateHandler = nil; ready.resume()
                case .failed(let error): listener.stateUpdateHandler = nil; ready.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        return URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!
    }

    func stop() { listener.cancel() }

    private func serve(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [answer] data, _, _, _ in
            let line = String(decoding: data ?? Data(), as: UTF8.self).split(separator: " ")
            let (status, body) = answer(line.count > 1 ? String(line[1]) : "/")
            let head = "HTTP/1.1 \(status) OK\r\nContent-Length: \(body.count)\r\nContent-Type: application/octet-stream\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
