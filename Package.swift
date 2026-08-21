// swift-tools-version: 5.9
import PackageDescription

/// Embed Info.plist so `Bundle.main.bundleIdentifier` is set (fixes Xcode “missing main bundle identifier” / window tabs).
private let embeddedInfoPlistPath = "\(Context.packageDirectory)/Sources/dubyu.rip/Info.plist"

let package = Package(
    name: "dubyu.rip",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "dubyu.rip", targets: ["dubyu.rip"])
    ],
    targets: [
        .executableTarget(
            name: "dubyu.rip",
            path: "Sources/dubyu.rip",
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
            name: "dubyu.ripTests",
            dependencies: ["dubyu.rip"],
            path: "Tests/dubyu.ripTests"
        )
    ]
)

