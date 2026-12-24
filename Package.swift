// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ImagoBook",
    defaultLocalization: "en",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "OpenBookCore", targets: ["OpenBookCore"])],
    targets: [
        .plugin(name: "CompileCatalog", capability: .buildTool()),
        .target(name: "OpenBookCore", plugins: ["CompileCatalog"]),
        .testTarget(name: "OpenBookCoreTests", dependencies: ["OpenBookCore"], resources: [.copy("Fixtures")])
    ],
    swiftLanguageModes: [.v6]
)
