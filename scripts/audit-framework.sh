#!/bin/bash
set -euo pipefail

FRAMEWORK_PATH="${1:-}"
[[ -n "$FRAMEWORK_PATH" ]] || {
    echo "usage: $0 /path/to/libgit2.xcframework" >&2
    exit 2
}
[[ -f "$FRAMEWORK_PATH/Info.plist" ]] || {
    echo "error: invalid XCFramework" >&2
    exit 1
}

EXPECTED_SLICES=(
    "ios-arm64:arm64"
    "ios-arm64-simulator:arm64"
    "ios-arm64_x86_64-maccatalyst:arm64 x86_64"
    "xros-arm64:arm64"
    "xros-arm64-simulator:arm64"
)
EXPECTED_SYMBOLS=(
    git_error_set_str
    git_libgit2_init
    git_libgit2_shutdown
    git_libgit2_version
    git_repository_open
    git_transport_register
)

reference_headers=""
for expected_slice in "${EXPECTED_SLICES[@]}"; do
    slice="${expected_slice%%:*}"
    expected_archs="${expected_slice#*:}"
    case "$slice" in
        ios-arm64)
            expected_platform="iPhoneOS"
            expected_minimum_os="18.0"
            ;;
        ios-arm64-simulator)
            expected_platform="iPhoneSimulator"
            expected_minimum_os="18.0"
            ;;
        ios-arm64_x86_64-maccatalyst)
            expected_platform="MacOSX"
            expected_minimum_os="18.0"
            ;;
        xros-arm64)
            expected_platform="XROS"
            expected_minimum_os="26.0"
            ;;
        xros-arm64-simulator)
            expected_platform="XRSimulator"
            expected_minimum_os="26.0"
            ;;
    esac
    framework="$FRAMEWORK_PATH/$slice/libgit2.framework"
    library="$framework/libgit2"

    [[ -f "$library" ]] || { echo "error: missing static library in $slice" >&2; exit 1; }
    [[ -f "$framework/Headers/git2.h" ]] || { echo "error: missing git2.h in $slice" >&2; exit 1; }
    [[ -f "$framework/Headers/libgit2.h" ]] || { echo "error: missing umbrella header in $slice" >&2; exit 1; }
    [[ -f "$framework/Headers/git2/sys/errors.h" ]] || { echo "error: missing sys/errors.h in $slice" >&2; exit 1; }
    [[ -f "$framework/Headers/git2/sys/transport.h" ]] || { echo "error: missing sys/transport.h in $slice" >&2; exit 1; }
    [[ -f "$framework/Modules/module.modulemap" ]] || { echo "error: missing module map in $slice" >&2; exit 1; }
    [[ ! -e "$FRAMEWORK_PATH/$slice/Headers/module.modulemap" ]] || {
        echo "error: flat library-style module map remains in $slice" >&2
        exit 1
    }

    if [[ "$slice" == *-maccatalyst ]]; then
        [[ -L "$framework/Versions/Current" ]] || {
            echo "error: Catalyst framework is not versioned" >&2
            exit 1
        }
        info_plist="$framework/Versions/Current/Resources/Info.plist"
        [[ -f "$info_plist" ]] || {
            echo "error: missing Catalyst Info.plist" >&2
            exit 1
        }
    else
        info_plist="$framework/Info.plist"
        [[ -f "$info_plist" ]] || {
            echo "error: missing framework Info.plist in $slice" >&2
            exit 1
        }
    fi
    plutil -lint "$info_plist" >/dev/null || {
        echo "error: invalid framework Info.plist in $slice" >&2
        exit 1
    }
    actual_platform="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleSupportedPlatforms:0' "$info_plist")"
    actual_minimum_os="$(/usr/libexec/PlistBuddy -c 'Print :MinimumOSVersion' "$info_plist")"
    [[ "$actual_platform" == "$expected_platform" ]] || {
        echo "error: $slice supports $actual_platform, expected $expected_platform" >&2
        exit 1
    }
    [[ "$actual_minimum_os" == "$expected_minimum_os" ]] || {
        echo "error: $slice minimum OS is $actual_minimum_os, expected $expected_minimum_os" >&2
        exit 1
    }

    actual_archs="$(lipo -archs "$library")"
    for arch in $expected_archs; do
        [[ " $actual_archs " == *" $arch "* ]] || {
            echo "error: $slice missing $arch" >&2
            exit 1
        }
    done

    symbols="$(nm -gU "$library" 2>/dev/null || true)"
    for symbol in "${EXPECTED_SYMBOLS[@]}"; do
        grep -q " _${symbol}$" <<<"$symbols" || {
            echo "error: $slice does not export $symbol" >&2
            exit 1
        }
    done

    grep -q '#define LIBGIT2_VERSION           "1.9.0"' "$framework/Headers/git2/version.h" || {
        echo "error: unexpected libgit2 version in $slice" >&2
        exit 1
    }
    if rg -n '^\s*#\s*include\s*[<"]git2/' "$framework/Headers" >/dev/null; then
        echo "error: unqualified git2 header import remains in $slice" >&2
        exit 1
    fi
    if rg -n '^\s*#\s*include\s*"' "$framework/Headers" >/dev/null; then
        echo "error: quoted framework header import remains in $slice" >&2
        exit 1
    fi

    if [[ -z "$reference_headers" ]]; then
        reference_headers="$framework/Headers"
    else
        diff -qr "$reference_headers" "$framework/Headers" >/dev/null || {
            echo "error: headers differ in $slice" >&2
            exit 1
        }
    fi
done

slice_count="$(find "$FRAMEWORK_PATH" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
[[ "$slice_count" == "5" ]] || {
    echo "error: expected 5 slices, found $slice_count" >&2
    exit 1
}

smoke_root="$(mktemp -d "${TMPDIR:-/tmp}/libgit2-module-audit.XXXXXX")"
trap 'rm -rf "$smoke_root"' EXIT
printf '%s\n' \
    '#include <libgit2/git2.h>' \
    '#include <libgit2/git2/sys/errors.h>' \
    '#include <libgit2/git2/sys/transport.h>' \
    'int main(void) { return git_libgit2_features(); }' \
    > "$smoke_root/module-smoke.c"
printf '%s\n' \
    'import libgit2' \
    'var iterator: OpaquePointer?' \
    '_ = git_reference_iterator_new(&iterator, nil)' \
    > "$smoke_root/importer-smoke.swift"
xcrun --sdk iphonesimulator clang \
    -target "arm64-apple-ios18.0-simulator" \
    -fmodules \
    -fmodules-cache-path="$smoke_root/module-cache" \
    -F "$FRAMEWORK_PATH/ios-arm64-simulator" \
    -Werror=non-modular-include-in-framework-module \
    -Werror=quoted-include-in-framework-header \
    -Werror=incomplete-umbrella \
    -Wno-documentation-deprecated-sync \
    -fsyntax-only "$smoke_root/module-smoke.c"
xcrun --sdk iphonesimulator swiftc \
    -target "arm64-apple-ios18.0-simulator" \
    -module-cache-path "$smoke_root/swift-module-cache" \
    -F "$FRAMEWORK_PATH/ios-arm64-simulator" \
    -typecheck "$smoke_root/importer-smoke.swift"
rm -rf "$smoke_root"
trap - EXIT

echo "libgit2 XCFramework audit passed"
