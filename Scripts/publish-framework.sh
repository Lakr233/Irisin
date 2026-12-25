#!/usr/bin/env bash
#
# Publishes the IrisinKit.xcframework.zip a CI run built as the release
# storage.X.Y.Z, and points Package.swift at it. The tag vX.Y.Z comes after
# the commit of that file: a Swift package names its binary by checksum
# (Documentation/IrisinKit.md).
#
# Usage: publish-framework.sh <CI run id>

set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
run="${1:?usage: publish-framework.sh <CI run id>}"
repository="Lakr233/Irisin"
version="$(make -C "$root" --no-print-directory print-version)"
tag="storage.$version"

conclusion="$(gh run view "$run" --repo "$repository" --json conclusion --jq .conclusion)"
if [[ "$conclusion" != success ]]; then
    echo "error: CI run $run ended '$conclusion'" >&2
    exit 65
fi

download="$(mktemp -d -t irisin-framework.XXXXXX)"
trap 'rm -rf -- "${download:?}"' EXIT
gh run download "$run" --repo "$repository" --pattern 'irisinkit-*' --dir "$download"
archive="$(find "$download" -name IrisinKit.xcframework.zip)"
[[ -f "$archive" ]] || { echo "error: run $run has no IrisinKit.xcframework.zip" >&2; exit 66; }

unzip -q "$archive" -d "$download/contents"
built="$(plutil -extract CFBundleShortVersionString raw \
    "$download/contents/IrisinKit.xcframework/ios-arm64/IrisinKit.framework/Info.plist")"
if [[ "$built" != "$version" ]]; then
    echo "error: run $run built $built, and this checkout is $version" >&2
    exit 65
fi

# A published file is never replaced: someone's Package.resolved has its
# checksum.
if gh release view "$tag" --repo "$repository" >/dev/null 2>&1; then
    echo "error: $tag is published already" >&2
    exit 65
fi
commit="$(gh run view "$run" --repo "$repository" --json headSha --jq .headSha)"
# GitHub lists releases by the date of their commit, and Get Test Update takes
# the first (TestUpdate.swift). Tagged on the last version's commit, this one
# never is, and an installed Irisin is not offered a release with no package.
latest="$(gh api "repos/$repository/releases/latest" --jq .tag_name)"
target="$(gh api "repos/$repository/commits/$latest" --jq .sha)"
gh release create "$tag" "$archive" --repo "$repository" --target "$target" \
    --prerelease --latest=false --title "IrisinKit $version (file for Package.swift)" \
    --notes "The file the \`Package.swift\` of v$version names, built from $commit. See Documentation/IrisinKit.md."

checksum="$(shasum -a 256 "$archive" | awk '{ print $1 }')"
"$root/Scripts/write-package-manifest.py" "$version" "$checksum"
echo "Package.swift names $tag, $checksum"

newest="$(gh api "repos/$repository/releases?per_page=1" --jq '.[0].tag_name')"
if [[ "$newest" == "$tag" ]]; then
    echo "error: $tag is listed before $latest, so Get Test Update finds no package" >&2
    exit 65
fi
