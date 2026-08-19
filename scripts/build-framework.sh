#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
SOURCE_DIR="${LIBGIT2_SOURCE_DIR:-$ROOT_DIR}"
BUILD_ROOT="$ROOT_DIR/.build"
SLICE_ROOT="$BUILD_ROOT/slices"
FRAMEWORK_ROOT="$BUILD_ROOT/frameworks"
OUT_DIR="$BUILD_ROOT/libgit2.xcframework"
ZIP_PATH="$BUILD_ROOT/libgit2.xcframework.zip"
RELEASE_NOTES="$BUILD_ROOT/release.md"
MODULE_MAP="$ROOT_DIR/apple/include/module.modulemap"
FRAMEWORK_INFO_PLIST="$ROOT_DIR/apple/Info.plist"
EXPECTED_SOURCE_REVISION="885ad64e444de9479043c0ebb2d1c9e02a9e750c"

MIN_IOS_VERSION="18.0"
MIN_CATALYST_VERSION="18.0"
MIN_XROS_VERSION="26.0"

die() { echo "error: $*" >&2; exit 1; }
info() { echo "==> $*"; }

for command_name in cmake ditto git lipo nm perl plutil rg swift xcodebuild xcrun; do
    command -v "$command_name" >/dev/null || die "$command_name not found"
done

[[ -f "$SOURCE_DIR/CMakeLists.txt" ]] || die "libgit2 source not found: $SOURCE_DIR"
[[ -f "$MODULE_MAP" ]] || die "module map not found: $MODULE_MAP"
[[ -f "$FRAMEWORK_INFO_PLIST" ]] || die "framework Info.plist not found"

source_revision="$(git -C "$SOURCE_DIR" rev-parse HEAD)"
if [[ "$source_revision" != "$EXPECTED_SOURCE_REVISION" ]]; then
    if ! git -C "$SOURCE_DIR" diff --quiet "$EXPECTED_SOURCE_REVISION" -- CMakeLists.txt cmake deps include src; then
        die "libgit2 source differs from tested revision $EXPECTED_SOURCE_REVISION"
    fi
    info "Source files match tested revision $EXPECTED_SOURCE_REVISION"
else
    info "Building tested source revision $source_revision"
fi

COMMON_CMAKE_OPTIONS=(
    -DBUILD_SHARED_LIBS=OFF
    -DBUILD_TESTS=OFF
    -DBUILD_EXAMPLES=OFF
    -DBUILD_CLI=OFF
    -DUSE_SSH=OFF
    -DUSE_HTTPS=SecureTransport
    -DUSE_THREADS=ON
    -DUSE_COMPRESSION=builtin
    -DREGEX_BACKEND=builtin
    -DUSE_HTTP_PARSER=builtin
    -DUSE_GSSAPI=OFF
    -DUSE_ICONV=OFF
    -DCMAKE_BUILD_TYPE=Release
    "-DCMAKE_C_FLAGS_RELEASE=-Os -DNDEBUG"
    -DSECURITY_FOUND=TRUE
    -DSECURITY_HAS_SSLCREATECONTEXT=TRUE
    -DCOREFOUNDATION_FOUND=TRUE
)

build_slice() {
    local name="$1"
    local system_name="$2"
    local sdk_name="$3"
    local arch="$4"
    local deployment_target="$5"
    local compiler_target="${6:-}"
    local build_dir="$SLICE_ROOT/$name/build"
    local install_dir="$SLICE_ROOT/$name/install"
    local sdk_path
    sdk_path="$(xcrun --sdk "$sdk_name" --show-sdk-path)"

    info "Building $name"
    rm -rf "$build_dir" "$install_dir"
    mkdir -p "$build_dir"

    cmake_options=(
        -DCMAKE_SYSTEM_NAME="$system_name"
        -DCMAKE_OSX_ARCHITECTURES="$arch"
        -DCMAKE_OSX_SYSROOT="$sdk_path"
        -DCMAKE_OSX_DEPLOYMENT_TARGET="$deployment_target"
        -DCMAKE_INSTALL_PREFIX="$install_dir"
    )
    if [[ -n "$compiler_target" ]]; then
        cmake_options+=(
            -DCMAKE_C_COMPILER_TARGET="$compiler_target"
            -DCMAKE_C_FLAGS="-target $compiler_target"
        )
    fi

    cmake -S "$SOURCE_DIR" -B "$build_dir" "${COMMON_CMAKE_OPTIONS[@]}" "${cmake_options[@]}"
    cmake --build "$build_dir" --config Release --parallel
    cmake --install "$build_dir" --config Release

    [[ -f "$install_dir/lib/libgit2.a" ]] || die "missing libgit2.a for $name"
    [[ -f "$install_dir/include/git2.h" ]] || die "missing headers for $name"
}

stage_framework() {
    local archive="$1"
    local headers="$2"
    local stage_name="$3"
    local supported_platform="$4"
    local minimum_os_version="$5"
    local framework="$FRAMEWORK_ROOT/$stage_name/libgit2.framework"
    local info_plist

    rm -rf "$framework"
    if [[ "$stage_name" == *-maccatalyst ]]; then
        mkdir -p "$framework/Versions/A/Headers"
        mkdir -p "$framework/Versions/A/Modules"
        mkdir -p "$framework/Versions/A/Resources"
        cp "$archive" "$framework/Versions/A/libgit2"
        cp -R "$headers/." "$framework/Versions/A/Headers/"
        cp "$MODULE_MAP" "$framework/Versions/A/Modules/module.modulemap"
        info_plist="$framework/Versions/A/Resources/Info.plist"
        cp "$FRAMEWORK_INFO_PLIST" "$info_plist"
        ln -s A "$framework/Versions/Current"
        ln -s Versions/Current/libgit2 "$framework/libgit2"
        ln -s Versions/Current/Headers "$framework/Headers"
        ln -s Versions/Current/Modules "$framework/Modules"
        ln -s Versions/Current/Resources "$framework/Resources"
    else
        mkdir -p "$framework/Headers" "$framework/Modules"
        cp "$archive" "$framework/libgit2"
        cp -R "$headers/." "$framework/Headers/"
        cp "$MODULE_MAP" "$framework/Modules/module.modulemap"
        info_plist="$framework/Info.plist"
        cp "$FRAMEWORK_INFO_PLIST" "$info_plist"
    fi

    /usr/libexec/PlistBuddy -c 'Delete :CFBundleSupportedPlatforms' "$info_plist" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c 'Delete :MinimumOSVersion' "$info_plist" >/dev/null 2>&1 || true
    /usr/libexec/PlistBuddy -c 'Add :CFBundleSupportedPlatforms array' "$info_plist"
    /usr/libexec/PlistBuddy -c "Add :CFBundleSupportedPlatforms:0 string $supported_platform" "$info_plist"
    /usr/libexec/PlistBuddy -c "Add :MinimumOSVersion string $minimum_os_version" "$info_plist"

    # Framework consumers only receive a -F search path. Normalize every
    # libgit2-to-libgit2 import to a framework-qualified angle include while
    # leaving API declarations unchanged.
    while IFS= read -r -d '' header; do
        perl -pi -e '
            s{^(\s*#\s*include\s*)"libgit2/git2/([^"]+)"}{$1<libgit2/git2/$2>};
            s{^(\s*#\s*include\s*)"git2/([^"]+)"}{$1<libgit2/git2/$2>};
            s{^(\s*#\s*include\s*)"([^"]+)"}{$1<libgit2/git2/$2>};
        ' "$header"
    done < <(find -H "$framework/Headers" -type f -name '*.h' -print0)

    {
        printf '%s\n' \
            '#include <libgit2/git2.h>' \
            '#include <libgit2/git2/sys/errors.h>' \
            '#include <libgit2/git2/sys/transport.h>'
    } > "$framework/Headers/libgit2.h"

    printf '%s\n' "$framework"
}

rm -rf "$SLICE_ROOT" "$FRAMEWORK_ROOT" "$OUT_DIR"
rm -f "$ZIP_PATH" "$RELEASE_NOTES"
mkdir -p "$SLICE_ROOT" "$FRAMEWORK_ROOT"

build_slice ios-arm64 iOS iphoneos arm64 "$MIN_IOS_VERSION"
build_slice ios-arm64-simulator iOS iphonesimulator arm64 "$MIN_IOS_VERSION"
build_slice catalyst-arm64 Darwin macosx arm64 "$MIN_CATALYST_VERSION" "arm64-apple-ios${MIN_CATALYST_VERSION}-macabi"
build_slice catalyst-x86_64 Darwin macosx x86_64 "$MIN_CATALYST_VERSION" "x86_64-apple-ios${MIN_CATALYST_VERSION}-macabi"
build_slice xros-arm64 visionOS xros arm64 "$MIN_XROS_VERSION"
build_slice xros-arm64-simulator visionOS xrsimulator arm64 "$MIN_XROS_VERSION"

catalyst_install="$SLICE_ROOT/catalyst/install"
mkdir -p "$catalyst_install/lib" "$catalyst_install/include"
lipo -create "$SLICE_ROOT/catalyst-arm64/install/lib/libgit2.a" "$SLICE_ROOT/catalyst-x86_64/install/lib/libgit2.a" -output "$catalyst_install/lib/libgit2.a"
cp -R "$SLICE_ROOT/catalyst-arm64/install/include/." "$catalyst_install/include/"

ios_framework="$(stage_framework "$SLICE_ROOT/ios-arm64/install/lib/libgit2.a" "$SLICE_ROOT/ios-arm64/install/include" ios-arm64 iPhoneOS "$MIN_IOS_VERSION")"
simulator_framework="$(stage_framework "$SLICE_ROOT/ios-arm64-simulator/install/lib/libgit2.a" "$SLICE_ROOT/ios-arm64-simulator/install/include" ios-arm64-simulator iPhoneSimulator "$MIN_IOS_VERSION")"
catalyst_framework="$(stage_framework "$catalyst_install/lib/libgit2.a" "$catalyst_install/include" ios-arm64_x86_64-maccatalyst MacOSX "$MIN_CATALYST_VERSION")"
xros_framework="$(stage_framework "$SLICE_ROOT/xros-arm64/install/lib/libgit2.a" "$SLICE_ROOT/xros-arm64/install/include" xros-arm64 XROS "$MIN_XROS_VERSION")"
xros_simulator_framework="$(stage_framework "$SLICE_ROOT/xros-arm64-simulator/install/lib/libgit2.a" "$SLICE_ROOT/xros-arm64-simulator/install/include" xros-arm64-simulator XRSimulator "$MIN_XROS_VERSION")"

info "Creating libgit2.xcframework"
xcodebuild -create-xcframework -framework "$ios_framework" -framework "$simulator_framework" -framework "$catalyst_framework" -framework "$xros_framework" -framework "$xros_simulator_framework" -output "$OUT_DIR"

"$ROOT_DIR/scripts/audit-framework.sh" "$OUT_DIR"

info "Creating SwiftPM archive"
ditto -c -k --sequesterRsrc --keepParent "$OUT_DIR" "$ZIP_PATH"
checksum="$(swift package compute-checksum "$ZIP_PATH")"

{
    printf '# libgit2-rootshell binary release\n\n'
    printf -- '- Package version: 0.1.0\n'
    printf -- '- libgit2 version: 1.9.0\n'
    printf -- '- Tested source revision: `%s`\n' "$EXPECTED_SOURCE_REVISION"
    printf -- '- SwiftPM checksum: `%s`\n' "$checksum"
    printf -- '- Configuration: static, SecureTransport HTTPS, built-in compression and regex, threads enabled, SSH disabled\n'
    printf -- '- Slices: iOS device/simulator, Mac Catalyst arm64/x86_64, visionOS device/simulator\n'
} > "$RELEASE_NOTES"

info "Artifact: $ZIP_PATH"
info "Checksum: $checksum"
