import Foundation

public enum ObfuscationKind: Hashable {
    case idpf
    case adobe
}

/// What META-INF/encryption.xml says: which fonts are merely obfuscated, and whether
/// anything is really encrypted (DRM), which this reader can't open.
public struct EncryptionInfo {
    public let obfuscatedFonts: [String: ObfuscationKind]
    public let isProtected: Bool

    public static let none = EncryptionInfo(obfuscatedFonts: [:], isProtected: false)

    static let idpfAlgorithm = "http://www.idpf.org/2008/embedding"
    static let adobeAlgorithm = "http://ns.adobe.com/pdf/enc#RC"

    /// URIs in encryption.xml are relative to the container root, so `packagePath` isn't used for them.
    public static func parse(_ data: Data, packagePath: String) throws -> EncryptionInfo {
        let root = try XMLDocumentParser.parseLenient(data)
        var fonts: [String: ObfuscationKind] = [:]
        var protected = false
        for encrypted in root.descendants() where encrypted.name == "encrypteddata" {
            let algorithm = encrypted.first { $0.name == "encryptionmethod" }?.attribute("algorithm") ?? ""
            let uri = encrypted.first { $0.name == "cipherreference" }?.attribute("uri")
            switch algorithm {
            case idpfAlgorithm:
                if let uri { fonts[ZipContainer.normalize(uri)] = .idpf }
            case adobeAlgorithm:
                if let uri { fonts[ZipContainer.normalize(uri)] = .adobe }
            default:
                protected = true
            }
        }
        return EncryptionInfo(obfuscatedFonts: fonts, isProtected: protected)
    }
}
