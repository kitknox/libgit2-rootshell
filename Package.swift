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
            url: "https://github.com/kitknox/libgit2-rootshell/releases/download/v0.1.6/libgit2.xcframework.zip",
            checksum: "bb8ace2a620f67a89b4fec011909b0cf6b73e026fce5ff5822fefdd8f1faed37"
        ),
    ]
)
