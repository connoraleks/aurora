import Foundation

/// The `ComicInfo.xml` many comic files carry (the Anansi Project schema used by
/// ComicRack, Kavita, Komga and Panels). Only the fields the reader uses.
public struct ComicInfo: Equatable, Sendable {
    public var title: String?
    public var series: String?
    public var number: String?
    public var volume: Int?
    public var year: Int?
    public var writers: [String] = []
    public var pageCount: Int?
    /// "YesAndRightToLeft": manga read right to left.
    public var isRightToLeft = false
    /// Page indexes the file marks as double-page spreads.
    public var doublePages: Set<Int> = []

    public init() {}

    /// "Saga #12", the title, or the series, whichever the file has.
    public var displayTitle: String? {
        if let series, !series.isEmpty {
            if let number, !number.isEmpty { return "\(series) #\(number)" }
            if let volume { return "\(series) Vol. \(volume)" }
            if let title, !title.isEmpty { return "\(series): \(title)" }
            return series
        }
        return title.flatMap { $0.isEmpty ? nil : $0 }
    }

    public static func parse(_ data: Data) -> ComicInfo? {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), delegate.sawRoot else { return nil }
        return delegate.info
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        var info = ComicInfo()
        var sawRoot = false
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?, attributes: [String: String] = [:]) {
            text = ""
            if name == "ComicInfo" { sawRoot = true }
            if name == "Page", let image = attributes["Image"].flatMap(Int.init) {
                let type = attributes["Type"]?.lowercased() ?? ""
                if attributes["DoublePage"]?.lowercased() == "true" || type == "doublepage" || type == "spread" {
                    info.doublePages.insert(image)
                }
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            text += string
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            text = ""
            guard !value.isEmpty else { return }
            switch name {
            case "Title": info.title = value
            case "Series": info.series = value
            case "Number": info.number = value
            case "Volume": info.volume = Int(value)
            case "Year": info.year = Int(value)
            case "Writer":
                info.writers = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
            case "PageCount": info.pageCount = Int(value)
            case "Manga": info.isRightToLeft = value.lowercased() == "yesandrighttoleft"
            default: break
            }
        }
    }
}
