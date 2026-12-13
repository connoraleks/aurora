import Cunrar
import Foundation
import ZIPFoundation

public enum ComicImportError: Error, Equatable {
    case unreadable
    case encrypted
    case noPages
}

/// Turns a RAR comic (CBR) into a zip (CBZ) once, at import. RAR can't be read page by
/// page cheaply: in a "solid" archive every page has to be unpacked from the start. A
/// stored zip can, so the reader only ever opens zips and PDFs.
public enum ComicRarConverter {
    /// Unpacks the RAR's pages (and its ComicInfo.xml) in one pass, then stores them in a
    /// new zip at `destination`. Pages keep their names, so their order is unchanged.
    public static func convert(rar source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("rar-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        // Original name -> unpacked file.
        let unpacked = try unpack(source, into: work)
        guard unpacked.contains(where: { ComicPageOrder.isPage($0.name) }) else { throw ComicImportError.noPages }

        try? fm.removeItem(at: destination)
        let archive: Archive
        do {
            archive = try Archive(url: destination, accessMode: .create)
        } catch {
            throw ComicImportError.unreadable
        }
        for item in unpacked {
            // Images are already compressed: storing them keeps page loads fast.
            try archive.addEntry(with: item.name, fileURL: item.file, compressionMethod: .none)
        }
    }

    private static func unpack(_ source: URL, into work: URL) throws -> [(name: String, file: URL)] {
        var flags = RAROpenArchiveDataEx()
        flags.OpenMode = UInt32(RAR_OM_EXTRACT)
        let handle = source.path.withCString { path -> UnsafeMutableRawPointer? in
            flags.ArcName = UnsafeMutablePointer(mutating: path)
            return UnsafeMutableRawPointer(RAROpenArchiveEx(&flags))
        }
        guard let handle, flags.OpenResult == ERAR_SUCCESS else {
            if let handle { RARCloseArchive(handle) }
            throw ComicImportError.unreadable
        }
        defer { RARCloseArchive(handle) }
        if flags.Flags & UInt32(ROADF_ENCHEADERS) != 0 { throw ComicImportError.encrypted }

        var results: [(name: String, file: URL)] = []
        var header = RARHeaderDataEx()
        var counter = 0
        while true {
            let read = RARReadHeaderEx(handle, &header)
            if read == ERAR_END_ARCHIVE { break }
            guard read == ERAR_SUCCESS else { throw ComicImportError.unreadable }

            let name = withUnsafePointer(to: &header.FileName.0) { String(cString: $0) }
                .replacingOccurrences(of: "\\", with: "/")
            let clean = ZipContainer.normalize(name)
            let isDirectory = header.Flags & UInt32(RHDF_DIRECTORY) != 0
            let wanted = !isDirectory && !clean.isEmpty
                && (ComicPageOrder.isPage(clean) || (clean as NSString).lastPathComponent.lowercased() == "comicinfo.xml")
            if wanted {
                if header.Flags & UInt32(RHDF_ENCRYPTED) != 0 { throw ComicImportError.encrypted }
                counter += 1
                let ext = (clean as NSString).pathExtension
                let file = work.appendingPathComponent(String(format: "%06d.%@", counter, ext))
                let result = file.path.withCString { dest in
                    RARProcessFile(handle, RAR_EXTRACT, nil, UnsafeMutablePointer(mutating: dest))
                }
                guard result == ERAR_SUCCESS else {
                    throw result == ERAR_MISSING_PASSWORD || result == ERAR_BAD_PASSWORD
                        ? ComicImportError.encrypted : ComicImportError.unreadable
                }
                results.append((clean, file))
            } else {
                guard RARProcessFile(handle, RAR_SKIP, nil, nil) == ERAR_SUCCESS else { throw ComicImportError.unreadable }
            }
        }
        return results
    }
}
