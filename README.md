# libgit2 for rootshell

This repository is the [rootshell](https://www.rootshell.com)-maintained fork
of [libgit2/libgit2](https://github.com/libgit2/libgit2). It packages the exact
libgit2 source already tested by rootshell as a public Swift binary package and
does not automatically track later upstream changes.

- Tested upstream revision:
  [`b8daf342ed4303f3d6d91255ffc2cde9bfe0f786`](https://github.com/libgit2/libgit2/commit/b8daf342ed4303f3d6d91255ffc2cde9bfe0f786)
- Reported libgit2 version: 2.0.0-rc.1
- Swift product and Clang module: `libgit2`
- Package release: `0.1.7`

The Apple build preserves rootshell's existing configuration: libgit2 is a
static library, HTTPS uses SecureTransport, compression and regular-expression
support are built in, threading is enabled, and libgit2's SSH backend is
disabled because rootshell registers its own smart SSH transport.

## Supported platforms

- iOS 18 or later: arm64 device and arm64 simulator
- Mac Catalyst 18 or later: arm64 and x86_64
- visionOS 26 or later: arm64 device and arm64 simulator

Each XCFramework slice contains a static library and a namespaced
`Headers/libgit2` directory with the Clang module map.

## Swift Package Manager

Link the `libgit2` product with this dependency:

```swift
.package(
    url: "https://github.com/kitknox/libgit2-rootshell.git",
    exact: "0.1.7"
)
```

The package downloads the public `libgit2.xcframework.zip` release asset.
Headers are available through the `libgit2` Clang module, including
`<libgit2/git2.h>`, `<libgit2/git2/sys/errors.h>`, and
`<libgit2/git2/sys/transport.h>`.

## Apple framework development

Build and audit every supported slice from this checkout:

```bash
./scripts/build-framework.sh
```

Generated CMake trees, framework staging directories, the XCFramework, ZIP,
and release notes remain under the ignored `.build` directory.

Release maintainers publish a clean build with:

```bash
./scripts/release.sh v0.1.7
```

The release script checks out the tested upstream revision in a detached
worktree before building, verifies that the packaging branch contains no
tracked `.github` path, audits the result, updates the SwiftPM checksum,
creates the tag, and publishes the GitHub release.

For local rootshell development, build this checkout and temporarily change
the binary target in `Package.swift` to:

```swift
.binaryTarget(name: "libgit2", path: ".build/libgit2.xcframework")
```

Then use the checkout as an Xcode local package override. Restore the remote
binary target and resolve packages to return to the pinned public release.

## Licensing and issues

libgit2 remains licensed under GPLv2 with a linking exception; see
[`COPYING`](COPYING). Report reproducible upstream libgit2 problems to the
[upstream project](https://github.com/libgit2/libgit2/issues). Report rootshell
integration problems in the
[rootshell issue tracker](https://github.com/kitknox/rootshell/issues).
