import CryptoKit
@testable import ReaderKit
import XCTest

final class FontObfuscationTests: XCTestCase {
    private func hex(_ data: some Sequence<UInt8>) -> String { data.map { String(format: "%02x", $0) }.joined() }

    func testIDPFKeyIsSHA1OfIdentifierWithoutWhitespace() {
        let key = FontObfuscation.key(forIdentifier: " urn:uuid:12345678-1234-1234-1234-123456789abc\n", kind: .idpf)
        XCTAssertEqual(hex(key), hex(Insecure.SHA1.hash(data: Data("urn:uuid:12345678-1234-1234-1234-123456789abc".utf8))))
        let adobe = FontObfuscation.key(forIdentifier: "urn:uuid:12345678-1234-1234-1234-123456789abc", kind: .adobe)
        XCTAssertEqual(hex(adobe), "12345678123412341234123456789abc")
    }

    func testDeobfuscationIsAnInvolutionOverThePrefixOnly() {
        let original = Data((0 ..< 2000).map { UInt8($0 % 251) })
        let key = Data(repeating: 0xAB, count: 20)
        let once = FontObfuscation.deobfuscate(original, key: key, kind: .idpf)
        XCTAssertNotEqual(once.prefix(1040), original.prefix(1040))
        XCTAssertEqual(once.suffix(from: 1040), original.suffix(from: 1040))
        XCTAssertEqual(FontObfuscation.deobfuscate(once, key: key, kind: .idpf), original)
    }

    func testEncryptionInfoFlagsDRMButNotFonts() throws {
        let xml = "<encryption xmlns='urn:oasis:names:tc:opendocument:xmlns:container' xmlns:enc='http://www.w3.org/2001/04/xmlenc#'><enc:EncryptedData><enc:EncryptionMethod Algorithm='http://www.idpf.org/2008/embedding'/><enc:CipherData><enc:CipherReference URI='OEBPS/fonts/a.otf'/></enc:CipherData></enc:EncryptedData></encryption>"
        let info = try EncryptionInfo.parse(Data(xml.utf8), packagePath: "OEBPS/content.opf")
        XCTAssertFalse(info.isProtected)
        XCTAssertEqual(info.obfuscatedFonts["OEBPS/fonts/a.otf"], .idpf)
        let drm = xml.replacingOccurrences(of: "http://www.idpf.org/2008/embedding", with: "http://www.w3.org/2001/04/xmlenc#aes128-cbc")
        XCTAssertTrue(try EncryptionInfo.parse(Data(drm.utf8), packagePath: "OEBPS/content.opf").isProtected)
    }
}
