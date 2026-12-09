import Foundation
import Observation
import ReadiumNavigator
import ReadiumShared
import UIKit

/// State for one open book: the publication, where the reader is, and the
/// navigator that renders it.
@MainActor
@Observable
final class ReaderModel {
    enum LoadState {
        case loading
        case ready(Publication)
        case failed(String)
    }

    let bookId: UUID
    private(set) var loadState: LoadState = .loading
    private(set) var title: String
    private(set) var chapter: String?
    private(set) var percent: Double
    private(set) var tableOfContents: [ReaderTOCItem] = []
    var fontScale: Double = UserDefaults.standard.object(forKey: "reader.fontScale") as? Double ?? 1.0 {
        didSet {
            UserDefaults.standard.set(fontScale, forKey: "reader.fontScale")
            applyPreferences()
        }
    }

    @ObservationIgnored weak var navigator: EPUBNavigatorViewController?
    @ObservationIgnored private let library: LibraryStore
    @ObservationIgnored private let syncer: ProgressSyncer?
    @ObservationIgnored private var colorScheme: UIUserInterfaceStyle = .unspecified

    init(book: LocalBook, library: LibraryStore, api: AuroraAPI?) {
        bookId = book.id
        title = book.title
        chapter = book.chapter
        percent = book.percent
        self.library = library
        syncer = api.map { ProgressSyncer(api: $0, library: library, bookId: book.id) }
    }

    var initialLocation: Locator? {
        guard let json = library.book(id: bookId)?.lastLocatorJSON,
              let data = json.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data),
              let value = JSONValue(object)
        else { return nil }
        return try? Locator(json: value)
    }

    var isLinked: Bool { library.book(id: bookId)?.isLinked ?? false }

    func load() async {
        guard case .loading = loadState, let book = library.book(id: bookId) else { return }
        do {
            let publication = try await PublicationService.shared.open(fileAt: library.fileURL(for: book))
            library.update(bookId) { $0.lastOpenedAt = Date() }
            loadState = .ready(publication)
            if case .success(let links) = await publication.tableOfContents() {
                tableOfContents = ReaderTOCItem.flatten(links)
            }
        } catch {
            loadState = .failed(error.localizedDescription)
        }
    }

    func locationChanged(_ locator: Locator) {
        if let value = ProgressPolicy.percent(fromTotalProgression: locator.locations.totalProgression) {
            percent = value
        }
        chapter = locator.title ?? chapter
        let json = try? locator.jsonString()
        let percent = percent
        let chapter = chapter
        library.update(bookId) {
            $0.lastLocatorJSON = json ?? $0.lastLocatorJSON
            $0.percent = percent
            $0.chapter = chapter
        }
        syncer?.positionChanged()
    }

    /// Sends any unsynced position (on close or when the app goes to the background).
    func flush() {
        syncer?.positionChanged(force: true)
    }

    func go(to item: ReaderTOCItem) {
        Task { _ = await navigator?.go(to: item.link) }
    }

    func setColorScheme(_ style: UIUserInterfaceStyle) {
        colorScheme = style
        applyPreferences()
    }

    var preferences: EPUBPreferences {
        EPUBPreferences(
            fontSize: fontScale,
            publisherStyles: fontScale == 1.0 ? nil : false,
            theme: colorScheme == .dark ? .dark : .light
        )
    }

    private func applyPreferences() {
        navigator?.submitPreferences(preferences)
    }
}

/// A flattened table-of-contents row with its nesting depth.
struct ReaderTOCItem: Identifiable {
    let id = UUID()
    let link: Link
    let title: String
    let depth: Int

    static func flatten(_ links: [Link], depth: Int = 0) -> [ReaderTOCItem] {
        links.flatMap { link -> [ReaderTOCItem] in
            let title = link.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let row = title.isEmpty ? [] : [ReaderTOCItem(link: link, title: title, depth: depth)]
            return row + flatten(link.children, depth: depth + 1)
        }
    }
}
