// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "TailscodeMetal",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        .library(name: "TailscodeMetal", targets: ["TailscodeMetal"]),
        .executable(name: "meter-render", targets: ["meter-render"]),
        .executable(name: "colosseum-render", targets: ["colosseum-render"]),
    ],
    dependencies: [
        .package(path: "../TailscodeCore")
    ],
    targets: [
        .target(
            name: "TailscodeMetal",
            dependencies: [
                .product(name: "TailscodeCore", package: "TailscodeCore"),
                .product(name: "CRaidArt", package: "TailscodeCore"),
                .product(name: "CCastArt", package: "TailscodeCore"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "colosseum-render",
            dependencies: [
                "TailscodeMetal",
                .product(name: "TailscodeCore", package: "TailscodeCore"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "meter-render",
            dependencies: [
                "TailscodeMetal",
                .product(name: "TailscodeCore", package: "TailscodeCore"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "TailscodeMetalTests",
            dependencies: [
                "TailscodeMetal",
                .product(name: "TailscodeCore", package: "TailscodeCore"),
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
