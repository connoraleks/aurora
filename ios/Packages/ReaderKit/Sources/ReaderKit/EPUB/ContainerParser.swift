import Foundation

public enum ContainerParser {
    public enum Failure: Error { case noPackage }

    /// The zip path of the package document named by META-INF/container.xml.
    public static func packagePath(from data: Data) throws -> String {
        let root = try XMLDocumentParser.parseLenient(data)
        let rootfiles = root.descendants().filter { $0.name == "rootfile" }
        let package = rootfiles.first { $0.attribute("media-type") == "application/oebps-package+xml" } ?? rootfiles.first
        guard let path = package?.attribute("full-path"), !path.isEmpty else { throw Failure.noPackage }
        return ZipContainer.normalize(path)
    }
}
