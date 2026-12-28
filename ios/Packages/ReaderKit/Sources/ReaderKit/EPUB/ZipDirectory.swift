import Compression
import Foundation

/// Reads a zip from a `ByteSource`, an entry at a time: its list of entries first, then only the
/// stretch of the file each one is in. ZIPFoundation reads files on this device; this is for the rest.
struct ZipDirectory {
    struct Entry {
        let path: String
        fileprivate let method: UInt16
        fileprivate let isLocked: Bool
        fileprivate let packed: Int64
        fileprivate let unpacked: Int64
        fileprivate let start: Int64
    }

    let entries: [Entry]
    private let source: any ByteSource
    /// More than any page or chapter, so a broken zip can't fill the memory.
    private static let most: Int64 = 512 << 20

    init(_ source: any ByteSource) throws {
        self.source = source
        let (start, length) = try Self.find(in: source)
        let list = try source.read(start ..< start + length)
        var entries: [Entry] = []
        var at = 0
        while at + 46 <= list.count, list.number(at, 4) == 0x0201_4B50 {
            let name = Int(list.number(at + 28, 2)), extra = Int(list.number(at + 30, 2)), comment = Int(list.number(at + 32, 2))
            guard at + 46 + name + extra <= list.count else { throw ZipContainerError.cannotOpen }
            let bytes = list.part(at + 46, name)
            var sizes = [list.number(at + 24, 4), list.number(at + 20, 4), list.number(at + 42, 4)]
            Self.widen(&sizes, with: list.part(at + 46 + name, extra))
            let flags = list.number(at + 8, 2)
            // Names are UTF-8, or in the old DOS letters of whoever packed it. Then any one-byte
            // reading does: it only has to be the same each time.
            if let path = String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .isoLatin1), !path.hasSuffix("/"),
               sizes.allSatisfy({ $0 <= UInt64(source.size) || $0 <= UInt64(Self.most) }) {
                entries.append(Entry(path: path, method: UInt16(list.number(at + 10, 2)), isLocked: flags & 1 != 0,
                                     packed: Int64(sizes[1]), unpacked: Int64(sizes[0]), start: Int64(sizes[2])))
            }
            at += 46 + name + extra + comment
        }
        guard !entries.isEmpty else { throw ZipContainerError.cannotOpen }
        self.entries = entries
    }

    /// Where the list of entries is: said at the very end, with room for a comment after it.
    private static func find(in source: any ByteSource) throws -> (start: Int64, length: Int64) {
        let size = source.size
        let tail = try source.read(max(0, size - 66_000) ..< size)
        guard var at = (tail.count >= 22 ? tail.count - 22 : nil) else { throw ZipContainerError.cannotOpen }
        while tail.number(at, 4) != 0x0605_4B50 {
            guard at > 0 else { throw ZipContainerError.cannotOpen }
            at -= 1
        }
        var length = tail.number(at + 12, 4), start = tail.number(at + 16, 4)
        // A zip of 4 GB or more says it in a record of its own just before.
        if start == 0xFFFF_FFFF || length == 0xFFFF_FFFF || tail.number(at + 10, 2) == 0xFFFF, at >= 20, tail.number(at - 20, 4) == 0x0706_4B50 {
            let far = tail.number(at - 12, 8)
            guard far <= UInt64(max(0, size - 56)) else { throw ZipContainerError.cannotOpen }
            let record = try source.read(Int64(far) ..< Int64(far) + 56)
            guard record.number(0, 4) == 0x0606_4B50 else { throw ZipContainerError.cannotOpen }
            length = record.number(40, 8)
            start = record.number(48, 8)
        }
        guard start <= UInt64(size), length <= UInt64(size) - start, length <= UInt64(most) else { throw ZipContainerError.cannotOpen }
        return (Int64(start), Int64(length))
    }

    /// The sizes that didn't fit in four bytes, in the order the zip64 field gives them.
    private static func widen(_ sizes: inout [UInt64], with extra: Data) {
        guard sizes.contains(0xFFFF_FFFF) else { return }
        var at = 0
        while at + 4 <= extra.count {
            let length = Int(extra.number(at + 2, 2))
            if extra.number(at, 2) == 1 {
                var field = at + 4
                for index in sizes.indices where sizes[index] == 0xFFFF_FFFF && field + 8 <= min(extra.count, at + 4 + length) {
                    sizes[index] = extra.number(field, 8)
                    field += 8
                }
                return
            }
            at += 4 + length
        }
    }

    func data(of entry: Entry) throws -> Data {
        guard !entry.isLocked, entry.packed <= Self.most, entry.unpacked <= Self.most else { throw ZipContainerError.missingEntry(entry.path) }
        return try unpack(entry, packed(entry, entry.packed), to: Int(entry.unpacked))
    }

    /// The first bytes of an entry, for what a picture's own header says.
    func start(of entry: Entry, _ count: Int = 32 << 10) throws -> Data {
        guard !entry.isLocked, entry.unpacked > count else { return try data(of: entry) }
        // Pictures hardly get smaller in a zip, so twice as many are more than enough.
        return try unpack(entry, packed(entry, min(entry.packed, Int64(count) * 2)), to: count)
    }

    private func packed(_ entry: Entry, _ count: Int64) throws -> Data {
        // Its name is said again in front, with an extra field that can differ: read together, as
        // each reading is a trip to where the book is.
        guard entry.start + 30 <= source.size else { throw ZipContainerError.cannotOpen }
        var stretch = try source.read(entry.start ..< min(source.size, entry.start + 30 + Int64(entry.path.utf8.count) + 64 + count))
        guard stretch.count >= 30, stretch.number(0, 4) == 0x0403_4B50 else { throw ZipContainerError.cannotOpen }
        let front = 30 + Int(stretch.number(26, 2)) + Int(stretch.number(28, 2))
        let end = entry.start + Int64(front) + count
        guard end <= source.size else { throw ZipContainerError.cannotOpen }
        if front + Int(count) > stretch.count { stretch += try source.read(entry.start + Int64(stretch.count) ..< end) }
        return stretch.part(front, Int(count))
    }

    private func unpack(_ entry: Entry, _ packed: Data, to size: Int) throws -> Data {
        switch entry.method {
        case 0 where packed.count >= size: return packed.prefix(size)
        case 8: return try Self.inflate(packed, to: size, path: entry.path)
        default: throw ZipContainerError.missingEntry(entry.path)
        }
    }

    private static func inflate(_ packed: Data, to size: Int, path: String) throws -> Data {
        guard size > 0 else { return Data() }
        var out = Data(count: size)
        let written = out.withUnsafeMutableBytes { target in
            packed.withUnsafeBytes { source -> Int in
                guard let to = target.bindMemory(to: UInt8.self).baseAddress, let from = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(to, size, from, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard written == size else { throw ZipContainerError.missingEntry(path) }
        return out
    }
}

private extension Data {
    /// A number of `count` bytes, smallest first. Zero past the end.
    func number(_ at: Int, _ count: Int) -> UInt64 {
        guard at >= 0, at + count <= self.count else { return 0 }
        return (0 ..< count).reduce(0) { $0 | UInt64(self[startIndex + at + $1]) << (8 * UInt64($1)) }
    }

    func part(_ at: Int, _ count: Int) -> Data { subdata(in: startIndex + at ..< startIndex + at + count) }
}
