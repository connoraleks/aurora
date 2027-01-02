// swift-tools-version:5.9
// ReaderKit: Aurora's EPUB engine. Parses the book, resolves its CSS, typesets chapters
// into attributed text and paginates them with TextKit. Also opens comics (CBZ, CBR, PDF)
// as page images. No UI, so `swift test` runs on a Mac.
import PackageDescription

let package = Package(
    name: "ReaderKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "ReaderKit", targets: ["ReaderKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", from: "0.9.19"),
        // RAR archives (CBR comics). Wraps RARLAB's freeware UnRAR source, which allows use
        // in any software to read RAR files.
        .package(url: "https://github.com/mtgto/Unrar.swift.git", from: "0.5.4"),
    ],
    targets: [
        .target(name: "ReaderKit", dependencies: ["ZIPFoundation", .product(name: "Unrar", package: "Unrar.swift")]),
        .testTarget(name: "ReaderKitTests", dependencies: ["ReaderKit", "ZIPFoundation"], exclude: ["Answers"]),
    ]
)
