// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "ZmistCore",
    defaultLocalization: "en",
    platforms: [.macOS("14.4")],
    products: [
        .library(name: "ZmistCore", targets: ["ZmistCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.1"),
        .package(url: "https://github.com/weichsel/ZIPFoundation.git", exact: "0.9.20"),
    ],
    targets: [
        .target(
            name: "CSQLiteVec",
            path: "Vendor/CSQLiteVec",
            exclude: ["LICENSE-MIT"],
            cSettings: [
                .define("SQLITE_CORE"),
                .define("SQLITE_VEC_STATIC"),
                // Vendored as released; its warnings are not ours to fix.
                .unsafeFlags(["-w"]),
            ],
            linkerSettings: [.linkedLibrary("sqlite3")]
        ),
        .target(
            name: "CObjCException",
            path: "Bridges/CObjCException"
        ),
        .target(
            name: "ZmistCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "ZIPFoundation", package: "ZIPFoundation"),
                "CSQLiteVec",
                "CObjCException",
            ],
            path: "Sources",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "zmist-eval",
            dependencies: ["ZmistCore"],
            path: "Tools/ZmistEval",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ZmistCoreTests",
            dependencies: ["ZmistCore"],
            path: "Tests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
