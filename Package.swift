// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DualZalo",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "DualZalo", targets: ["DualZalo"])
    ],
    dependencies: [
        // Apple-style SwiftUI effects & transitions (shine, spray, glow, moving-parts).
        .package(url: "https://github.com/EmergeTools/Pow", exact: "1.0.6")
    ],
    targets: [
        .executableTarget(
            name: "DualZalo",
            dependencies: [
                .product(name: "Pow", package: "Pow")
            ],
            path: "Sources/DualZalo"
        ),
        .testTarget(
            name: "DualZaloTests",
            dependencies: ["DualZalo"],
            path: "Tests/DualZaloTests"
        )
    ]
)
