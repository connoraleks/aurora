import CryptoKit
import Foundation

public struct EPUBResource: Hashable {
    public let index: Int
    /// Zip path.
    public let href: String
    public let mediaType: String
    /// False for a spine item marked `linear="no"`: extra material outside the reading
    /// flow (notes, answers, pop-ups).
    public let linear: Bool

    public init(index: Int, href: String, mediaType: String, linear: Bool = true) {
        self.index = index
        self.href = href
        self.mediaType = mediaType
        self.linear = linear
    }
}

public enum EPUBError: LocalizedError, Equatable {
    case notAZip
    case missingContainer
    case missingPackage
    case protected
    case malformedChapter(href: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .notAZip: return "This file isn't an EPUB."
        case .missingContainer, .missingPackage: return "This EPUB is missing parts it needs to open."
        case .protected: return "This book is DRM-protected."
        case .malformedChapter(let href, _): return "The chapter \(href) couldn't be read."
        }
    }
}

/// One chapter's parsed XHTML and the stylesheets that apply to it, in cascade order.
public struct ChapterDOM {
    public let resource: EPUBResource
    public let root: XMLNode
    public let stylesheets: [CSSStylesheet]
    public let basePath: String
    /// Raw stylesheet text in document order (linked sheets, then `<style>` blocks as they appear).
    public let styleTexts: [String]

    public init(resource: EPUBResource, root: XMLNode, stylesheets: [CSSStylesheet], basePath: String, styleTexts: [String] = []) {
        self.resource = resource
        self.root = root
        self.stylesheets = stylesheets
        self.basePath = basePath
        self.styleTexts = styleTexts
    }

    public var body: XMLNode? { root.first { $0.name == "body" } }
}

/// An opened EPUB: metadata, reading order, contents, and access to its resources.
public final class EPUBDocument: @unchecked Sendable {
    public let metadata: EPUBMetadata
    public let readingOrder: [EPUBResource]
    public let tableOfContents: [TOCEntry]
    /// What the book says its sections are: EPUB 3 landmarks and the EPUB 2 guide
    /// ("toc", "copyright-page", "bodymatter", ...).
    public let landmarks: [Landmark]
    public let isProtected: Bool
    /// Stable key for this book's local data (positions, highlights): its unique identifier,
    /// or a hash of the file when it has none.
    public let bookKey: String

    private let zip: ZipContainer
    private let package: OPFPackage
    private let encryption: EncryptionInfo
    private let images = NSCache<NSString, PlatformImage>()

    public static func open(url: URL) throws -> EPUBDocument {
        guard let zip = try? ZipContainer(url: url) else { throw EPUBError.notAZip }
        return try EPUBDocument(zip: zip) { fileHashKey(url: url) }
    }

    /// A book that isn't a file on this device. It has the same `bookKey` as its file would.
    public static func open(source: any ByteSource) throws -> EPUBDocument {
        let zip: ZipContainer
        do {
            zip = try ZipContainer(source: source)
        } catch is ZipContainerError {
            throw EPUBError.notAZip
        }
        return try EPUBDocument(zip: zip) { hashKey(head: (try? source.read(0 ..< min(1 << 20, source.size))) ?? Data(), size: UInt64(source.size)) }
    }

    private init(zip: ZipContainer, hashKey: () -> String) throws {
        self.zip = zip
        guard let containerData = try? zip.data(at: "META-INF/container.xml") else { throw EPUBError.missingContainer }
        guard let packagePath = try? ContainerParser.packagePath(from: containerData),
              let packageData = try? zip.data(at: packagePath),
              let package = try? OPFParser.parse(packageData, packagePath: packagePath)
        else { throw EPUBError.missingPackage }
        self.package = package

        if let encryptionData = try? zip.data(at: "META-INF/encryption.xml") {
            encryption = (try? EncryptionInfo.parse(encryptionData, packagePath: packagePath)) ?? .none
        } else {
            encryption = .none
        }
        isProtected = encryption.isProtected
        if isProtected { throw EPUBError.protected }

        metadata = package.metadata
        var order: [EPUBResource] = []
        for item in package.spine {
            guard let manifestItem = package.manifest[item.idref], zip.contains(manifestItem.href) else { continue }
            order.append(EPUBResource(index: order.count, href: manifestItem.href, mediaType: manifestItem.mediaType, linear: item.linear))
        }
        readingOrder = order

        var toc: [TOCEntry] = []
        if let nav = package.navPath, let data = try? zip.data(at: nav) {
            toc = (try? NavParser.parseNav(data, navPath: nav)) ?? []
        }
        if toc.isEmpty, let ncx = package.ncxPath, let data = try? zip.data(at: ncx) {
            toc = (try? NavParser.parseNCX(data, ncxPath: ncx)) ?? []
        }
        tableOfContents = toc

        var marks = package.guide
        if let nav = package.navPath, let data = try? zip.data(at: nav) {
            marks += (try? NavParser.parseLandmarks(data, navPath: nav)) ?? []
        }
        landmarks = marks

        if let identifier = package.uniqueIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines), !identifier.isEmpty {
            bookKey = identifier
        } else {
            bookKey = hashKey()
        }
    }

    private static func fileHashKey(url: URL) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "sha256:" + url.lastPathComponent }
        defer { try? handle.close() }
        let head = (try? handle.read(upToCount: 1 << 20)) ?? Data()
        return hashKey(head: head, size: (try? handle.seekToEnd()) ?? UInt64(head.count))
    }

    private static func hashKey(head: Data, size: UInt64) -> String {
        var hasher = SHA256()
        hasher.update(data: head)
        hasher.update(data: Data(String(size).utf8))
        return "sha256:" + hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    /// The landmarks that point into a reading-order item, at its start or (with a
    /// fragment) part-way in.
    public func landmarks(at index: Int) -> [Landmark] {
        guard readingOrder.indices.contains(index) else { return [] }
        let href = readingOrder[index].href
        return landmarks.filter { $0.href == href }
    }

    /// The bytes of a resource, de-obfuscated when it's an obfuscated font.
    public func data(forHref href: String) throws -> Data {
        let path = ZipContainer.normalize(href)
        let data = try zip.data(at: path)
        if let kind = encryption.obfuscatedFonts[path], let identifier = package.uniqueIdentifier {
            return FontObfuscation.deobfuscate(data, key: FontObfuscation.key(forIdentifier: identifier, kind: kind), kind: kind)
        }
        return data
    }

    public func index(ofHref href: String) -> Int? {
        let path = ZipContainer.normalize(href)
        return readingOrder.first { $0.href == path }?.index
    }

    public func chapter(at index: Int) throws -> ChapterDOM {
        let resource = readingOrder[index]
        let root: XMLNode
        do {
            root = try XMLDocumentParser.parseLenient(try zip.data(at: resource.href))
        } catch {
            throw EPUBError.malformedChapter(href: resource.href, detail: String(describing: error))
        }

        var texts: [String] = []
        var sheets: [CSSStylesheet] = []
        var order = 0
        let head = root.first { $0.name == "head" }
        for node in head?.descendants() ?? [] where node.isElement {
            var text: String?
            var base = resource.href
            if node.name == "link",
               (node.attribute("rel") ?? "").lowercased().split(separator: " ").contains("stylesheet"),
               let href = node.attribute("href")
            {
                base = ZipContainer.resolve(href: href, relativeTo: resource.href)
                text = (try? zip.data(at: base)).map { String(decoding: $0, as: UTF8.self) }
            } else if node.name == "style" {
                text = node.textContent
            }
            guard let text else { continue }
            texts.append(text)
            let sheet = CSSStylesheet.parse(text, basePath: base, firstOrder: order)
            order += sheet.rules.count + 1
            sheets.append(sheet)
        }
        return ChapterDOM(resource: resource, root: root, stylesheets: sheets, basePath: resource.href, styleTexts: texts)
    }

    public func coverImageData() -> Data? {
        if let path = package.coverImagePath, let data = try? zip.data(at: path) { return data }
        if let item = package.manifest["cover"], item.mediaType.hasPrefix("image/"), let data = try? zip.data(at: item.href) {
            return data
        }
        guard !readingOrder.isEmpty, let first = try? chapter(at: 0) else { return nil }
        let image = first.root.first { node in
            (node.name == "img" && node.attribute("src") != nil)
                || (node.name == "image" && (node.attribute("xlink:href") ?? node.attribute("href")) != nil)
        }
        guard let image, let src = image.attribute("src") ?? image.attribute("xlink:href") ?? image.attribute("href") else { return nil }
        return try? zip.data(at: ZipContainer.resolve(href: src, relativeTo: first.basePath))
    }

    /// A decoded image from the book, cached.
    public func image(href: String) -> PlatformImage? {
        let path = ZipContainer.normalize(href)
        if let cached = images.object(forKey: path as NSString) { return cached }
        guard let data = try? zip.data(at: path) else { return nil }
        // UIImage can't read SVG; ornaments and dividers are often SVG.
        let isSVG = path.lowercased().hasSuffix(".svg") || SVGRenderer.looksLikeSVG(data)
        guard let image = isSVG ? SVGRenderer.image(from: data) : PlatformImage(data: data) else { return nil }
        images.setObject(image, forKey: path as NSString)
        return image
    }
}
