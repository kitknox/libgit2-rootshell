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
            url: "https://github.com/kitknox/libgit2-rootshell/releases/download/v0.1.4/libgit2.xcframework.zip",
            checksum: "e0411980e1f68c8c17631f6aa4734837ed556752ba955213a17d99a3c2db18e6"
        ),
    ]
)
