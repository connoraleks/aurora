import Foundation
import ReadiumNavigator
import ReadiumShared
import ReadiumStreamer
import UIKit

enum PublicationError: LocalizedError {
    case notAFile
    case cannotOpen(String)
    case protected
    case unsupported

    var errorDescription: String? {
        switch self {
        case .notAFile:
            return "That file couldn't be read."
        case .cannotOpen(let detail):
            return "This book couldn't be opened. \(detail)"
        case .protected:
            return "This book is DRM-protected (for example from Kindle or Apple Books), so it can't be opened here. You can still log your progress on the Aurora website."
        case .unsupported:
            return "Aurora reads EPUB books for now."
        }
    }
}

/// Opens local publication files with Readium.
@MainActor
final class PublicationService {
    static let shared = PublicationService()

    private let httpClient = DefaultHTTPClient()
    private lazy var assetRetriever = AssetRetriever(httpClient: httpClient)
    private lazy var opener = PublicationOpener(
        parser: DefaultPublicationParser(
            httpClient: httpClient,
            assetRetriever: assetRetriever,
            pdfFactory: DefaultPDFDocumentFactory()
        )
    )

    func open(fileAt url: URL) async throws -> Publication {
        guard let fileURL = FileURL(url: url) else { throw PublicationError.notAFile }

        let asset: Asset
        switch await assetRetriever.retrieve(url: fileURL) {
        case .success(let value):
            asset = value
        case .failure(let error):
            throw PublicationError.cannotOpen(String(describing: error))
        }

        switch await opener.open(asset: asset, allowUserInteraction: false) {
        case .success(let publication):
            if publication.isRestricted { throw PublicationError.protected }
            guard publication.conforms(to: .epub) else { throw PublicationError.unsupported }
            return publication
        case .failure(let error):
            throw PublicationError.cannotOpen(String(describing: error))
        }
    }
}
