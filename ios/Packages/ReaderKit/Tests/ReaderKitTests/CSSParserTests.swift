@testable import ReaderKit
import XCTest

final class CSSParserTests: XCTestCase {
    func testParsesRulesSpecificityAndMedia() {
        let css = "/* c */ @import url(x.css); p.note > em, h1 { color: #ff0000; margin: 1em 0 2em; } @media print { p { display:none } } @media screen { .x { font-weight: bold !important } } @font-face { font-family: 'Bookerly'; src: url(../fonts/B.otf) format('opentype'); font-style: italic; }"
        let sheet = CSSStylesheet.parse(css, basePath: "OEBPS/css/a.css")
        XCTAssertEqual(sheet.rules.count, 3)
        XCTAssertEqual(sheet.rules[0].specificity, 102)
        XCTAssertEqual(sheet.rules[1].selector.specificity, 1)
        XCTAssertEqual(sheet.rules[0].order, sheet.rules[1].order)
        XCTAssertEqual(sheet.rules[0].declarations.map(\.property), ["color", "margin-top", "margin-right", "margin-bottom", "margin-left"])
        XCTAssertEqual(sheet.rules[0].declarations[3].value, "2em")
        XCTAssertTrue(sheet.rules[2].declarations[0].important)
        XCTAssertEqual(sheet.fontFaces.first?.family, "Bookerly")
        XCTAssertEqual(sheet.fontFaces.first?.sources, ["OEBPS/fonts/B.otf"])
        XCTAssertEqual(sheet.fontFaces.first?.italic, true)
    }

    func testSelectorMatching() throws {
        let root = try XMLDocumentParser.parse(Data("<html><body><div class='chap'><p id='a' class='first'>x</p><p>y<em>z</em></p></div></body></html>".utf8))
        let ps = root.descendants().filter { $0.name == "p" }
        XCTAssertTrue(CSSSelector.parse("div.chap > p.first")!.matches(ps[0]))
        XCTAssertFalse(CSSSelector.parse("div.chap > p.first")!.matches(ps[1]))
        XCTAssertTrue(CSSSelector.parse("p + p")!.matches(ps[1]))
        XCTAssertTrue(CSSSelector.parse("body em")!.matches(ps[1].elementChildren[0]))
        XCTAssertTrue(CSSSelector.parse("p:first-child")!.matches(ps[0]))
        XCTAssertTrue(CSSSelector.parse("#a")!.matches(ps[0]))
        XCTAssertTrue(CSSSelector.parse("p:not(.first)")!.matches(ps[1]))
        XCTAssertEqual(CSSSelector.parse("p::first-letter")?.pseudoElement, "first-letter")
        XCTAssertNil(CSSSelector.parse("p:nth-child(2n)"))
        XCTAssertEqual(CSSSelector.parse("p::before")?.pseudoElement, "before")
    }

    func testEpubTypeAttributeSelector() throws {
        let root = try XMLDocumentParser.parse(Data("<html xmlns:epub='http://www.idpf.org/2007/ops'><body><aside epub:type='footnote rearnote'>n</aside></body></html>".utf8))
        let aside = try XCTUnwrap(root.first { $0.name == "aside" })
        XCTAssertTrue(CSSSelector.parse("aside[epub|type~='footnote']")!.matches(aside))
    }

    func testLengthsAndColours() {
        XCTAssertEqual(CSSLength.parse("1.5em")!.points(fontSize: 10, rootFontSize: 16), 15)
        XCTAssertEqual(CSSLength.parse("120%")!.points(fontSize: 10, rootFontSize: 16, percentOf: 50), 60)
        XCTAssertEqual(CSSLength.parse("0"), .zero)
        XCTAssertNil(CSSLength.parse("auto"))
        XCTAssertEqual(CSSColor.parse("rebeccapurple"), RGBA(hex: 0x663399))
        XCTAssertEqual(CSSColor.parse("#abc"), RGBA(hex: 0xAABBCC))
        XCTAssertEqual(CSSColor.parse("rgba(0, 0, 255, .5)"), RGBA(r: 0, g: 0, b: 1, a: 0.5))
    }

    func testFontShorthandAndDataURLs() {
        let decls = CSSStylesheet.parseDeclarations("font: italic bold 1.2em/1.5 \"Times New Roman\", serif; src: url(data:font/woff;base64,AAAA)")
        XCTAssertEqual(decls.map(\.property), ["font-style", "font-weight", "font-size", "line-height", "font-family", "src"])
        XCTAssertEqual(decls[4].value, "\"Times New Roman\", serif")
        XCTAssertEqual(CSSStylesheet.urls(in: decls[5].value), [])
    }
}
