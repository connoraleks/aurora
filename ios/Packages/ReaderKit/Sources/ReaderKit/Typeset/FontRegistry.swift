import CoreText
import Foundation
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Finds fonts by CSS family list: the book's embedded fonts first, then installed
/// families, then the system serif. Safe to use from background threads.
public final class FontRegistry: @unchecked Sendable {
    private struct Face {
        let weight: Int
        let italic: Bool
        let descriptor: CTFontDescriptor
    }

    private let document: EPUBDocument?
    private let lock = NSLock()
    private var faces: [String: [Face]] = [:]
    private var tried: Set<String> = []
    private var pending: [CSSFontFace] = []
    private var cache: [String: PlatformFont] = [:]
    private var smallCapsSupport: [String: Bool] = [:]

    public init(document: EPUBDocument?, fontFaces: [CSSFontFace] = []) {
        self.document = document
        pending = fontFaces
    }

    /// Adds `@font-face` rules; the files are loaded the first time a family is asked for.
    public func register(_ fontFaces: [CSSFontFace]) {
        lock.lock()
        defer { lock.unlock() }
        pending += fontFaces
    }

    public func font(families: [String], size: Double, weight: Int, italic: Bool, smallCaps: Bool) -> PlatformFont {
        let key = "\(families.joined(separator: ","))|\(size)|\(weight)|\(italic)|\(smallCaps)"
        lock.lock()
        defer { lock.unlock() }
        if let cached = cache[key] { return cached }
        loadPending()
        var result: PlatformFont?
        for family in families {
            if let font = resolve(family: family, size: size, weight: weight, italic: italic) {
                result = font
                break
            }
        }
        var font = result ?? Self.styled(Self.systemSerif(size: size), weight: weight, italic: italic)
        if smallCaps { font = Self.smallCaps(font) }
        cache[key] = font
        return font
    }

    /// Whether `font` has real small capitals; when it doesn't, the typesetter fakes them.
    public func hasSmallCaps(_ font: PlatformFont) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if let known = smallCapsSupport[font.fontName] { return known }
        let result = Self.supportsSmallCaps(font)
        smallCapsSupport[font.fontName] = result
        return result
    }

    static func supportsSmallCaps(_ font: PlatformFont) -> Bool {
        guard let features = CTFontCopyFeatures(font as CTFont) as? [[String: Any]] else { return false }
        for feature in features {
            if feature[kCTFontOpenTypeFeatureTag as String] as? String == "smcp" { return true }
            let type = feature[kCTFontFeatureTypeIdentifierKey as String] as? Int
            for selector in feature[kCTFontFeatureTypeSelectorsKey as String] as? [[String: Any]] ?? [] {
                if selector[kCTFontOpenTypeFeatureTag as String] as? String == "smcp" { return true }
                if type == kLowerCaseType, selector[kCTFontFeatureSelectorIdentifierKey as String] as? Int == kLowerCaseSmallCapsSelector {
                    return true
                }
            }
        }
        return false
    }

    static func resized(_ font: PlatformFont, to size: CGFloat) -> PlatformFont {
        #if canImport(UIKit)
        return font.withSize(size)
        #else
        return NSFont(descriptor: font.fontDescriptor, size: size) ?? font
        #endif
    }

    private func loadPending() {
        guard !pending.isEmpty else { return }
        let toLoad = pending
        pending = []
        for face in toLoad {
            let family = face.family.lowercased()
            for source in face.sources where !tried.contains(source + "|\(face.weight)|\(face.italic)") {
                tried.insert(source + "|\(face.weight)|\(face.italic)")
                guard let data = try? document?.data(forHref: source),
                      let descriptor = CTFontManagerCreateFontDescriptorFromData(data as CFData)
                else { continue }
                faces[family, default: []].append(Face(weight: face.weight, italic: face.italic, descriptor: descriptor))
                break
            }
        }
    }

    private func resolve(family: String, size: Double, weight: Int, italic: Bool) -> PlatformFont? {
        let name = family.lowercased()
        switch name {
        case "serif", "cursive", "fantasy", "ui-serif":
            return Self.styled(Self.systemSerif(size: size), weight: weight, italic: italic)
        case "sans-serif", "system-ui", "-apple-system", "ui-sans-serif":
            return Self.styled(PlatformFont.systemFont(ofSize: size), weight: weight, italic: italic)
        case "monospace", "ui-monospace":
            return Self.styled(PlatformFont(name: "Menlo", size: size) ?? PlatformFont.monospacedSystemFont(ofSize: size, weight: .regular), weight: weight, italic: italic)
        default:
            break
        }
        if let candidates = faces[name], !candidates.isEmpty {
            let best = candidates.min { a, b in
                let scoreA = (a.italic == italic ? 0 : 1000) + abs(a.weight - weight)
                let scoreB = (b.italic == italic ? 0 : 1000) + abs(b.weight - weight)
                return scoreA < scoreB
            }!
            var ctFont = CTFontCreateWithFontDescriptor(best.descriptor, size, nil)
            var traits: CTFontSymbolicTraits = []
            if italic, !best.italic { traits.insert(.traitItalic) }
            if weight >= 600, best.weight < 600 { traits.insert(.traitBold) }
            if !traits.isEmpty, let copy = CTFontCreateCopyWithSymbolicTraits(ctFont, size, nil, traits, traits) {
                ctFont = copy
            }
            return ctFont as PlatformFont
        }
        return Self.installed(family: family, size: size).map { Self.styled($0, weight: weight, italic: italic) }
    }

    // MARK: - Platform helpers

    static func systemSerif(size: Double) -> PlatformFont {
        let base = PlatformFont.systemFont(ofSize: size)
        #if canImport(UIKit)
        if let descriptor = base.fontDescriptor.withDesign(.serif) { return UIFont(descriptor: descriptor, size: size) }
        return base
        #else
        if let descriptor = base.fontDescriptor.withDesign(.serif), let font = NSFont(descriptor: descriptor, size: size) { return font }
        return base
        #endif
    }

    static func installed(family: String, size: Double) -> PlatformFont? {
        #if canImport(UIKit)
        let descriptor = UIFontDescriptor(fontAttributes: [.family: family])
        let font = UIFont(descriptor: descriptor, size: size)
        return font.familyName.caseInsensitiveCompare(family) == .orderedSame ? font : UIFont(name: family, size: size)
        #else
        let descriptor = NSFontDescriptor(fontAttributes: [.family: family])
        guard let font = NSFont(descriptor: descriptor, size: size) else { return NSFont(name: family, size: size) }
        return font.familyName?.caseInsensitiveCompare(family) == .orderedSame ? font : NSFont(name: family, size: size)
        #endif
    }

    static func styled(_ font: PlatformFont, weight: Int, italic: Bool) -> PlatformFont {
        #if canImport(UIKit)
        var traits = font.fontDescriptor.symbolicTraits
        if weight >= 600 { traits.insert(.traitBold) }
        if italic { traits.insert(.traitItalic) }
        guard traits != font.fontDescriptor.symbolicTraits, let descriptor = font.fontDescriptor.withSymbolicTraits(traits) else { return font }
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #else
        var traits = font.fontDescriptor.symbolicTraits
        if weight >= 600 { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        guard traits != font.fontDescriptor.symbolicTraits else { return font }
        return NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font
        #endif
    }

    static func smallCaps(_ font: PlatformFont) -> PlatformFont {
        #if canImport(UIKit)
        let settings: [[UIFontDescriptor.FeatureKey: Int]] = [[.type: kLowerCaseType, .selector: kLowerCaseSmallCapsSelector]]
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: settings])
        return UIFont(descriptor: descriptor, size: font.pointSize)
        #else
        let settings: [[NSFontDescriptor.FeatureKey: Int]] = [[.typeIdentifier: kLowerCaseType, .selectorIdentifier: kLowerCaseSmallCapsSelector]]
        let descriptor = font.fontDescriptor.addingAttributes([.featureSettings: settings])
        return NSFont(descriptor: descriptor, size: font.pointSize) ?? font
        #endif
    }
}
