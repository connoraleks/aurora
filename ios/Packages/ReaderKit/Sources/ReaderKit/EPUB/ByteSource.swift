import Foundation

/// Where a book's bytes come from when they aren't a file on this device: a book that is open
/// straight from somebody's computer, say. Read a stretch at a time, from any thread, and the
/// thread waits for it.
public protocol ByteSource: AnyObject, Sendable {
    var size: Int64 { get }
    /// These bytes, all of them. Throws when they can't be had.
    func read(_ range: Range<Int64>) throws -> Data
}

/// A book that is in memory whole.
public final class DataSource: ByteSource {
    private let data: Data

    public init(_ data: Data) { self.data = data }

    public var size: Int64 { Int64(data.count) }

    public func read(_ range: Range<Int64>) throws -> Data {
        guard range.lowerBound >= 0, range.upperBound <= size else { throw ZipContainerError.cannotOpen }
        return data.subdata(in: data.startIndex + Int(range.lowerBound) ..< data.startIndex + Int(range.upperBound))
    }
}
