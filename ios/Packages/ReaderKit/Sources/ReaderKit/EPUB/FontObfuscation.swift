import CryptoKit
import Foundation

/// Undoes the IDPF and Adobe font obfuscation publishers apply to embedded fonts.
public enum FontObfuscation {
    public static func key(forIdentifier identifier: String, kind: ObfuscationKind) -> Data {
        switch kind {
        case .idpf:
            let stripped = identifier.unicodeScalars.filter { ![" ", "\t", "\r", "\n"].contains($0) }
            return Data(Insecure.SHA1.hash(data: Data(String(String.UnicodeScalarView(stripped)).utf8)))
        case .adobe:
            var hex = identifier.lowercased()
            if hex.hasPrefix("urn:uuid:") { hex.removeFirst("urn:uuid:".count) }
            hex = hex.filter(\.isHexDigit)
            var bytes: [UInt8] = []
            var index = hex.startIndex
            while bytes.count < 16, let next = hex.index(index, offsetBy: 2, limitedBy: hex.endIndex) {
                bytes.append(UInt8(hex[index ..< next], radix: 16) ?? 0)
                index = next
            }
            return Data(bytes)
        }
    }

    public static func deobfuscate(_ data: Data, key: Data, kind: ObfuscationKind) -> Data {
        guard !key.isEmpty else { return data }
        let prefix = kind == .idpf ? 1040 : 1024
        var bytes = [UInt8](data)
        let keyBytes = [UInt8](key)
        for i in 0 ..< min(prefix, bytes.count) {
            bytes[i] ^= keyBytes[i % keyBytes.count]
        }
        return Data(bytes)
    }
}
