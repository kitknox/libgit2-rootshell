// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "libgit2-rootshell",
    platforms: [
        .iOS("18.0"),
        .macCatalyst("18.0"),
        .visionOS("26.0"),
    ],
    products: [
        .library(name: "libgit2", targets: ["libgit2"]),
    ],
    targets: [
        .binaryTarget(
            name: "libgit2",
            url: "https://github.com/kitknox/libgit2-rootshell/releases/download/v0.1.5/libgit2.xcframework.zip",
            checksum: "a47e57e90c5a9a6a3d6577e9d271aa5c0f8a1761b709167698c76bcc5d3373d8"
        ),
    ]
)
