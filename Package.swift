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
            url: "https://github.com/kitknox/libgit2-rootshell/releases/download/v0.1.7/libgit2.xcframework.zip",
            checksum: "de3f8c08bfbbe8fac3a1a0a249a7d23c95beb737ac2cd169c495563f9d526828"
        ),
    ]
)
