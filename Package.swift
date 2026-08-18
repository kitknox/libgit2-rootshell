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
            url: "https://github.com/kitknox/libgit2-rootshell/releases/download/v0.1.3/libgit2.xcframework.zip",
            checksum: "a82a66067e37bdac2083327cc4e23b45c21e0fa25a2584933db0e5edef2b5ee5"
        ),
    ]
)
