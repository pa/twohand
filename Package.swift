// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "padsnap",
    platforms: [.macOS(.v14)],
    targets: [
        // Declarations for Apple's private MultitouchSupport framework.
        .target(name: "CMultitouch", linkerSettings: [
            .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "MultitouchSupport"]),
        ]),
        .target(name: "PadKit"),
        .executableTarget(name: "padsnap", dependencies: ["PadKit", "CMultitouch"]),
        .executableTarget(name: "smoke", dependencies: ["PadKit"]),
        .testTarget(name: "PadKitTests", dependencies: ["PadKit"]),
    ]
)
