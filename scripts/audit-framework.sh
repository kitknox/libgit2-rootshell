#!/bin/bash
set -euo pipefail

FRAMEWORK_PATH="${1:-}"
[[ -n "$FRAMEWORK_PATH" ]] || { echo "usage: $0 /path/to/libgit2.xcframework" >&2; exit 2; }
[[ -f "$FRAMEWORK_PATH/Info.plist" ]] || { echo "error: invalid XCFramework" >&2; exit 1; }

EXPECTED_SLICES=(
    "ios-arm64:arm64:18.0"
    "ios-arm64-simulator:arm64:18.0"
    "ios-arm64_x86_64-maccatalyst:arm64 x86_64:18.0"
    "xros-arm64:arm64:26.0"
    "xros-arm64-simulator:arm64:26.0"
)
EXPECTED_SYMBOLS=(
    git_error_set_str
    git_libgit2_init
    git_libgit2_shutdown
    git_libgit2_version
    git_repository_open
    git_status_workdir
    git_status_entrycount
    git_status_byindex
    git_status_free
    git_transport_register
)

library_count="$(plutil -extract AvailableLibraries raw -o - "$FRAMEWORK_PATH/Info.plist")"
[[ "$library_count" == "5" ]] || { echo "error: expected 5 library records, found $library_count" >&2; exit 1; }

reference_headers=""
for expected_slice in "${EXPECTED_SLICES[@]}"; do
    slice="${expected_slice%%:*}"
    remainder="${expected_slice#*:}"
    expected_archs="${remainder%%:*}"
    expected_minimum_os="${remainder##*:}"
    slice_path="$FRAMEWORK_PATH/$slice"
    headers="$slice_path/Headers"
    library="$slice_path/libgit2.a"

    [[ -f "$library" ]] || { echo "error: missing static library in $slice" >&2; exit 1; }
    [[ -f "$headers/libgit2/git2.h" ]] || { echo "error: missing git2.h in $slice" >&2; exit 1; }
    [[ -f "$headers/libgit2/libgit2.h" ]] || { echo "error: missing umbrella header in $slice" >&2; exit 1; }
    [[ -f "$headers/libgit2/git2/sys/errors.h" ]] || { echo "error: missing sys/errors.h in $slice" >&2; exit 1; }
    [[ -f "$headers/libgit2/git2/sys/transport.h" ]] || { echo "error: missing sys/transport.h in $slice" >&2; exit 1; }
    [[ -f "$headers/libgit2/module.modulemap" ]] || { echo "error: missing namespaced module map in $slice" >&2; exit 1; }
    [[ ! -d "$slice_path/libgit2.framework" ]] || { echo "error: static library is wrapped in a framework in $slice" >&2; exit 1; }

    record_index=""
    for ((index = 0; index < library_count; index++)); do
        identifier="$(plutil -extract "AvailableLibraries.$index.LibraryIdentifier" raw -o - "$FRAMEWORK_PATH/Info.plist")"
        if [[ "$identifier" == "$slice" ]]; then
            record_index="$index"
            break
        fi
    done
    [[ -n "$record_index" ]] || { echo "error: no XCFramework record for $slice" >&2; exit 1; }
    library_path="$(plutil -extract "AvailableLibraries.$record_index.LibraryPath" raw -o - "$FRAMEWORK_PATH/Info.plist")"
    headers_path="$(plutil -extract "AvailableLibraries.$record_index.HeadersPath" raw -o - "$FRAMEWORK_PATH/Info.plist")"
    [[ "$library_path" == "libgit2.a" ]] || { echo "error: $slice LibraryPath is $library_path" >&2; exit 1; }
    [[ "$headers_path" == "Headers" ]] || { echo "error: $slice HeadersPath is $headers_path" >&2; exit 1; }

    actual_archs="$(lipo -archs "$library")"
    for arch in $expected_archs; do
        [[ " $actual_archs " == *" $arch "* ]] || { echo "error: $slice missing $arch" >&2; exit 1; }
    done
    minimum_versions="$(otool -l "$library" 2>/dev/null | awk '$1 == "minos" { print $2 }' | sort -u)"
    [[ "$minimum_versions" == "$expected_minimum_os" ]] || {
        echo "error: $slice object minimum versions are '$minimum_versions', expected $expected_minimum_os" >&2
        exit 1
    }

    symbols="$(nm -gU "$library" 2>/dev/null || true)"
    for symbol in "${EXPECTED_SYMBOLS[@]}"; do
        grep -q " _${symbol}$" <<<"$symbols" || { echo "error: $slice does not export $symbol" >&2; exit 1; }
    done

    grep -Fq '#define LIBGIT2_VERSION           "2.0.0-rc.1"' "$headers/libgit2/git2/version.h" || {
        echo "error: unexpected libgit2 version in $slice" >&2
        exit 1
    }
    if rg -n '^\s*#\s*include\s*[<"]git2/' "$headers/libgit2" >/dev/null; then
        echo "error: unqualified git2 header import remains in $slice" >&2
        exit 1
    fi
    if rg -n '^\s*#\s*include\s*"' "$headers/libgit2" >/dev/null; then
        echo "error: quoted library header import remains in $slice" >&2
        exit 1
    fi

    if [[ -z "$reference_headers" ]]; then
        reference_headers="$headers"
    else
        diff -qr "$reference_headers" "$headers" >/dev/null || { echo "error: headers differ in $slice" >&2; exit 1; }
    fi
done

smoke_root="$(mktemp -d "${TMPDIR:-/tmp}/libgit2-module-audit.XXXXXX")"
trap 'rm -rf "$smoke_root"' EXIT
printf '%s\n' \
    '#include <libgit2/git2.h>' \
    '#include <libgit2/git2/sys/errors.h>' \
    '#include <libgit2/git2/sys/transport.h>' \
    'int main(void) { return git_libgit2_features(); }' \
    > "$smoke_root/module-smoke.c"
printf '%s\n' 'import libgit2' 'var iterator: OpaquePointer?' '_ = git_reference_iterator_new(&iterator, nil)' \
    > "$smoke_root/importer-smoke.swift"
xcrun --sdk iphonesimulator clang \
    -target "arm64-apple-ios18.0-simulator" \
    -fmodules \
    -fmodules-cache-path="$smoke_root/module-cache" \
    -I "$FRAMEWORK_PATH/ios-arm64-simulator/Headers" \
    -Werror=non-modular-include-in-framework-module \
    -Werror=quoted-include-in-framework-header \
    -Werror=incomplete-umbrella \
    -Wno-documentation-deprecated-sync \
    -fsyntax-only "$smoke_root/module-smoke.c"
xcrun --sdk iphonesimulator swiftc \
    -target "arm64-apple-ios18.0-simulator" \
    -module-cache-path "$smoke_root/swift-module-cache" \
    -I "$FRAMEWORK_PATH/ios-arm64-simulator/Headers" \
    -typecheck "$smoke_root/importer-smoke.swift"

echo "libgit2 XCFramework audit passed"
