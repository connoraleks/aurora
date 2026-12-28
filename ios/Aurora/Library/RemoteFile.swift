import Foundation
import ReaderKit

/// A file of a borrowed book, read straight from its owner's iCloud as the reader goes, a piece at
/// a time. No piece is ever kept on this device: what was read stays in memory for a while, and is
/// gone when the book closes.
///
/// `read` waits for the answer, so it is called from the threads that draw pages and play audio,
/// never from the main one.
final class RemoteFile: ByteSource, @unchecked Sendable {
    let number: Int
    let ext: String
    let size: Int64
    private let block: Int64
    private let get: @Sendable (ClosedRange<Int64>, @escaping SharedCopy.Done) -> Void

    /// How much of the file is kept, the pieces read longest ago going first.
    private static let kept = 48 << 20

    private let lock = NSCondition()
    private var blocks: [Int64: Data] = [:]
    private var order: [Int64] = []
    private var coming: Set<Int64> = []
    private var isClosed = false

    init(_ number: Int, of copy: SharedCopy) {
        self.number = number
        ext = copy.files[number].ext
        size = copy.files[number].size
        block = copy.piece
        get = { copy.get(number, $0, $1) }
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
        guard range.lowerBound >= 0, range.upperBound <= size else { throw CloudProblem.troubled }
        guard !range.isEmpty else { return Data() }
        var found = Data(capacity: range.count)
        var next = range.lowerBound / block
        let last = (range.upperBound - 1) / block
        while next <= last {
            let run = try blocks(from: next, through: last)
            let from = max(range.lowerBound, next * block) - next * block
            let to = min(range.upperBound, next * block + Int64(run.count)) - next * block
            found += run.subdata(in: run.startIndex + Int(from) ..< run.startIndex + Int(to))
            next = next + (Int64(run.count) + block - 1) / block
        }
        return found
    }

    /// The block at `first`, and those after it that come with it in one go.
    private func blocks(from first: Int64, through last: Int64) throws -> Data {
        lock.lock()
        while !isClosed, blocks[first] == nil, coming.contains(first) { lock.wait() }
        if isClosed {
            lock.unlock()
            throw CloudProblem.letGo
        }
        if let block = blocks[first] {
            if let index = order.lastIndex(of: first) { order.append(order.remove(at: index)) }
            lock.unlock()
            return block
        }
        var end = first
        while end < last, end - first + 1 < SharedCopy.atOnce, blocks[end + 1] == nil, !coming.contains(end + 1) { end += 1 }
        let run = first ... end
        coming.formUnion(run)
        lock.unlock()

        let got = Result { try fetch(run) }
        return try lock.withLock {
            coming.subtract(run)
            lock.broadcast()
            let data = try got.get()
            guard !isClosed else { throw CloudProblem.letGo }
            for number in run {
                let from = Int((number - first) * block)
                blocks[number] = data.subdata(in: data.startIndex + from ..< data.startIndex + min(data.count, from + Int(block)))
                order.append(number)
            }
            while order.count > max(1, Self.kept / Int(block)) { blocks[order.removeFirst()] = nil }
            return data
        }
    }

    /// The whole file, for one that is small enough to have in memory at once.
    func whole(progress: @escaping @Sendable (Double) -> Void) async throws -> Data {
        try await Self.waiting { [self] in
            var data = Data(capacity: Int(size))
            while Int64(data.count) < size {
                if lock.withLock({ isClosed }) { throw CloudProblem.letGo }
                let next = Int64(data.count) / block
                data += try fetch(next ... min(next + SharedCopy.atOnce / 2, (size + block - 1) / block) - 1)
                progress(Double(data.count) / Double(size))
            }
            return data
        }
    }

    /// Does work that waits for iCloud away from Swift's own threads, which are few.
    static func waiting<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try work() }) }
        }
    }

    private func fetch(_ pieces: ClosedRange<Int64>) throws -> Data {
        let wanted = min(size, (pieces.upperBound + 1) * block) - pieces.lowerBound * block
        var problem: Error = CloudProblem.notAnswering
        for attempt in 0 ..< 3 {
            if attempt > 0 { Thread.sleep(forTimeInterval: Double(attempt) * 0.5) }
            guard !lock.withLock({ isClosed }) else { throw CloudProblem.letGo }
            let answered = DispatchSemaphore(value: 0)
            let answer = Answer()
            get(pieces) {
                answer.value = $0
                answered.signal()
            }
            answered.wait()
            do {
                let data = try answer.value.get()
                if Int64(data.count) == wanted { return data }
                problem = CloudProblem.troubled
            } catch {
                guard [.notAnswering, .troubled].contains(error as? CloudProblem) else { throw error }
                problem = error
            }
        }
        throw problem
    }

    /// Written once before `signal`, and read after `wait`.
    private final class Answer: @unchecked Sendable {
        var value: Result<Data, Error> = .failure(CloudProblem.notAnswering)
    }
}
