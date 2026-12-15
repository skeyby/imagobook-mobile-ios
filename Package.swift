// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ImagoBook",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "OpenBookCore", targets: ["OpenBookCore"])],
    targets: [
        .target(name: "OpenBookCore"),
        .testTarget(name: "OpenBookCoreTests", dependencies: ["OpenBookCore"], resources: [.copy("Fixtures")])
    ],
    swiftLanguageModes: [.v6]
)
