import Foundation
import ReaderKit

/// The way in to somebody's computer: where it is, and the ticket that opens it for an hour. Read
/// from any thread, and given again by the main one.
final class ComputerPass: @unchecked Sendable {
    private let lock = NSCondition()
    private var given: (base: URL, ticket: String)?
    private var isClosed = false
    /// Gets another ticket, and gives it to `take`, or calls `close`.
    var renew: (@Sendable () -> Void)?

    var now: (base: URL, ticket: String)? { lock.withLock { given } }

    func take(_ base: URL, _ ticket: String) {
        lock.withLock {
            given = (base, ticket)
            lock.broadcast()
        }
    }

    func close() {
        lock.withLock {
            isClosed = true
            lock.broadcast()
        }
    }

    /// Waits for a ticket after the one that was refused. Nil when there is none to be had.
    fileprivate func after(_ ticket: String) -> (base: URL, ticket: String)? {
        renew?()
        return lock.withLock {
            let end = Date().addingTimeInterval(20)
            while !isClosed, given?.ticket == ticket, lock.wait(until: end) {}
            return isClosed || given?.ticket == ticket ? nil : given
        }
    }
}

/// A file of a borrowed book, read straight from its owner's computer as the reader goes. Nothing
/// of it is ever written here: what was read stays in memory for a while, and is gone when the
/// book closes.
///
/// `read` waits for the answer, so it is called from the threads that draw pages and play audio,
/// never from the main one.
final class RemoteFile: ByteSource, @unchecked Sendable {
    let number: Int
    let ext: String
    let size: Int64
    private let pass: ComputerPass
    private let transport: PlaceTransport

    private static let block: Int64 = 64 << 10
    /// How much one request asks for: ways in from outside don't let much more through at once.
    private static let most = 8 << 20
    /// How much of the file is kept, the blocks read longest ago going first.
    private static let kept = 48 << 20

    private let lock = NSCondition()
    private var blocks: [Int64: Data] = [:]
    private var order: [Int64] = []
    private var coming: Set<Int64> = []
    private var isClosed = false

    init(number: Int, ext: String, size: Int64, pass: ComputerPass, transport: PlaceTransport) {
        self.number = number
        self.ext = ext
        self.size = size
        self.pass = pass
        self.transport = transport
    }

    /// The book closed: whoever waits stops waiting, and what was read is forgotten.
    func close() {
        lock.withLock {
            isClosed = true
            blocks = [:]
            order = []
            lock.broadcast()
        }
    }

    func read(_ range: Range<Int64>) throws -> Data {
        guard range.lowerBound >= 0, range.upperBound <= size else { throw ComputerProblem.troubled }
        guard !range.isEmpty else { return Data() }
        var found = Data(capacity: range.count)
        var next = range.lowerBound / Self.block
        let last = (range.upperBound - 1) / Self.block
        while next <= last {
            let run = try blocks(from: next, through: last)
            let from = max(range.lowerBound, next * Self.block) - next * Self.block
            let to = min(range.upperBound, next * Self.block + Int64(run.count)) - next * Self.block
            found += run.subdata(in: run.startIndex + Int(from) ..< run.startIndex + Int(to))
            next = next + (Int64(run.count) + Self.block - 1) / Self.block
        }
        return found
    }

    /// The block at `first`, and those after it that come with it in one go.
    private func blocks(from first: Int64, through last: Int64) throws -> Data {
        lock.lock()
        while !isClosed, blocks[first] == nil, coming.contains(first) { lock.wait() }
        if isClosed {
            lock.unlock()
            throw ComputerProblem.letGo(.loan)
        }
        if let block = blocks[first] {
            if let index = order.lastIndex(of: first) { order.append(order.remove(at: index)) }
            lock.unlock()
            return block
        }
        var end = first
        while end < last, end - first + 1 < Int64(Self.most) / Self.block, blocks[end + 1] == nil, !coming.contains(end + 1) { end += 1 }
        let run = first ... end
        coming.formUnion(run)
        lock.unlock()

        let got = Result { try fetch(first * Self.block ..< min(size, (end + 1) * Self.block)) }
        return try lock.withLock {
            coming.subtract(run)
            lock.broadcast()
            let data = try got.get()
            guard !isClosed else { throw ComputerProblem.letGo(.loan) }
            for block in run {
                let from = Int((block - first) * Self.block)
                blocks[block] = data.subdata(in: data.startIndex + from ..< data.startIndex + min(data.count, from + Int(Self.block)))
                order.append(block)
            }
            while order.count > Self.kept / Int(Self.block) { blocks[order.removeFirst()] = nil }
            return data
        }
    }

    /// The whole file, for one that is small enough to have in memory at once.
    func whole(progress: @escaping @Sendable (Double) -> Void) async throws -> Data {
        try await Self.waiting { [self] in
            var data = Data(capacity: Int(size))
            while Int64(data.count) < size {
                if lock.withLock({ isClosed }) { throw ComputerProblem.letGo(.loan) }
                data += try fetch(Int64(data.count) ..< min(size, Int64(data.count + Self.most / 4)))
                progress(Double(data.count) / Double(size))
            }
            return data
        }
    }

    /// Does work that waits for the other end away from Swift's own threads, which are few.
    static func waiting<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try work() }) }
        }
    }

    private func fetch(_ range: Range<Int64>) throws -> Data {
        var problem = ComputerProblem.notAnswering(.loan)
        for attempt in 0 ..< 3 {
            if attempt > 0 { Thread.sleep(forTimeInterval: Double(attempt) * 0.5) }
            guard !lock.withLock({ isClosed }), var way = pass.now else { throw ComputerProblem.letGo(.loan) }
            var answer = ask(range, way)
            // The hour is over.
            if case .success((_, let response)) = answer, response.statusCode == 401 {
                guard let new = pass.after(way.ticket) else { throw ComputerProblem.letGo(.loan) }
                way = new
                answer = ask(range, way)
            }
            guard case .success((let data, let response)) = answer else { continue }
            switch response.statusCode {
            case 206 where data.count == range.count: return data
            // Something in between that doesn't know about parts of a file.
            case 200 where Int64(data.count) == size: return data.subdata(in: data.startIndex + Int(range.lowerBound) ..< data.startIndex + Int(range.upperBound))
            case 401: throw ComputerProblem.letGo(.loan)
            // Not there, or another file by now.
            case 404, 416: throw ComputerProblem.gone(.loan)
            case let status where ComputerProblem.isOff(status): continue
            default: problem = .troubled
            }
        }
        throw problem
    }

    private func ask(_ range: Range<Int64>, _ way: (base: URL, ticket: String)) -> Result<(Data, HTTPURLResponse), Error> {
        var request = URLRequest(url: way.base.appendingPathComponent("books/borrowed/\(number)"))
        request.timeoutInterval = 20
        request.setValue("Bearer \(way.ticket)", forHTTPHeaderField: "Authorization")
        request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        let answered = DispatchSemaphore(value: 0)
        let answer = Answer()
        transport.send(request) {
            answer.value = $0
            answered.signal()
        }
        answered.wait()
        return answer.value
    }

    /// Written once before `signal`, and read after `wait`.
    private final class Answer: @unchecked Sendable {
        var value: Result<(Data, HTTPURLResponse), Error> = .failure(URLError(.unknown))
    }
}
