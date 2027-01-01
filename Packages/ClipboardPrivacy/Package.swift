// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "ClipboardPrivacy",
    platforms: [.macOS(.v26)],
    products: [.library(name: "ClipboardPrivacy", targets: ["ClipboardPrivacy"])],
    dependencies: [
        .package(url: "https://github.com/sqlcipher/SQLCipher.swift.git", exact: "4.22.0")
    ],
    targets: [
        .target(
            name: "ClipboardPrivacy", dependencies: [.product(name: "SQLCipher", package: "SQLCipher.swift")],
            cSettings: [.define("SQLITE_HAS_CODEC")]),
        .testTarget(name: "ClipboardPrivacyTests", dependencies: ["ClipboardPrivacy"])
    ]
)
