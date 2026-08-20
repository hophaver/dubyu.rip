// swift-tools-version: 5.9
import PackageDescription

/// Embed Info.plist so `Bundle.main.bundleIdentifier` is set (fixes Xcode “missing main bundle identifier” / window tabs).
private let embeddedInfoPlistPath = "\(Context.packageDirectory)/Sources/Mp3DuBloader/Info.plist"

let package = Package(
    name: "dubyu.rip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "dubyu.rip", targets: ["Mp3DuBloader"]),
        .executable(name: "Mp3DuBloader", targets: ["Mp3DuBloader"])
    ],
    targets: [
        .executableTarget(
            name: "Mp3DuBloader",
            path: "Sources/Mp3DuBloader",
            exclude: ["Info.plist"],
            resources: [
                .copy("Resources")
            ],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate", "-Xlinker", "__TEXT", "-Xlinker", "__info_plist", "-Xlinker",
                    embeddedInfoPlistPath
                ])
            ]
        ),
        .testTarget(
            name: "Mp3DuBloaderTests",
            dependencies: ["Mp3DuBloader"],
            path: "Tests/Mp3DuBloaderTests"
        )
    ]
)
