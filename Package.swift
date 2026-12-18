// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "apple-speech-mcp",
    platforms: [.macOS("27.0")],
    targets: [
        .target(name: "SpeechMCPCore"),
        .executableTarget(
            name: "apple-speech-mcp",
            dependencies: ["SpeechMCPCore"],
            linkerSettings: [
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Resources/Info.plist",
                ])
            ]
        ),
        .testTarget(name: "SpeechMCPCoreTests", dependencies: ["SpeechMCPCore"]),
    ]
)
