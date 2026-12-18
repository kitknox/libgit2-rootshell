#!/bin/bash
set -euo pipefail

version="${1:-}"
if [[ ! "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "usage: $0 vMAJOR.MINOR.PATCH" >&2
    exit 1
fi

script_dir="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
repo_root="$(dirname "$script_dir")"
expected_source_revision="b8daf342ed4303f3d6d91255ffc2cde9bfe0f786"
expected_origin="git@github.com:kitknox/libgit2-rootshell.git"
temp_root=""

cleanup() {
    if [[ -n "$temp_root" ]]; then
        git -C "$repo_root" worktree remove --force "$temp_root/source" >/dev/null 2>&1 || true
        rm -rf "$temp_root"
    fi
}
trap cleanup EXIT

cd "$repo_root"

git diff --quiet && git diff --cached --quiet || {
    echo "error: release requires a clean libgit2 worktree" >&2
    exit 1
}
[[ -z "$(git status --porcelain --untracked-files=normal)" ]] || {
    echo "error: release requires a clean libgit2 worktree" >&2
    exit 1
}
git rev-parse --verify "refs/tags/$version" >/dev/null 2>&1 && {
    echo "error: tag already exists: $version" >&2
    exit 1
}
[[ "$(git remote get-url origin)" == "$expected_origin" ]] || {
    echo "error: origin must be $expected_origin" >&2
    exit 1
}
if git ls-files | grep -Eq '(^|/)\.github(/|$)'; then
    echo "error: release tree must not track any .github path" >&2
    exit 1
fi

for command_name in gh git swift; do
    command -v "$command_name" >/dev/null || {
        echo "error: required command not found: $command_name" >&2
        exit 1
    }
done
gh auth status >/dev/null
git cat-file -e "$expected_source_revision^{commit}"

temp_root="$(mktemp -d "${TMPDIR:-/tmp}/libgit2-rootshell-release.XXXXXX")"
git worktree add --detach "$temp_root/source" "$expected_source_revision"

LIBGIT2_SOURCE_DIR="$temp_root/source" LIBGIT2_FRAMEWORK_VERSION="${version#v}" "$repo_root/scripts/build-framework.sh"

asset="$repo_root/.build/libgit2.xcframework.zip"
release_notes="$repo_root/.build/release.md"
checksum="$(swift package compute-checksum "$asset")"

VERSION="$version" CHECKSUM="$checksum" perl -0pi -e '
    s{/releases/download/v[^/]+/libgit2\.xcframework\.zip}{/releases/download/$ENV{VERSION}/libgit2.xcframework.zip};
    s{checksum: "[a-f0-9]+"}{checksum: "$ENV{CHECKSUM}"};
' Package.swift

swift package dump-package >/dev/null
git diff --check
git add Package.swift
if ! git diff --cached --quiet; then
    git commit -m "Prepare $version binary release"
fi

git tag -a "$version" -m "libgit2-rootshell $version"
git push origin main
git push origin "$version"
gh release create "$version" "$asset#libgit2.xcframework.zip" --repo kitknox/libgit2-rootshell --title "libgit2-rootshell $version" --notes-file "$release_notes" --verify-tag

echo "Published $version with SwiftPM checksum $checksum"
