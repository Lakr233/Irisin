#!/usr/bin/env bash
#
# Packs the two Release builds of IrisinKit.framework, device and simulator,
# into IrisinKit.xcframework and its zip, and checks what an app with nothing
# but that file would find out by itself.
#
# Usage: package-framework.sh <Build/Products> <output directory> <version>

set -euo pipefail

products="$1"
output="$2"
version="$3"

fail() {
    echo "error: $*" >&2
    exit 65
}

staging="$(mktemp -d -t irisin-framework.XXXXXX)"
trap 'rm -rf -- "${staging:?}"' EXIT

arguments=()
for platform in iphoneos iphonesimulator; do
    built="$products/Release-$platform/IrisinKit.framework"
    [[ -d "$built" ]] || fail "$built was not built"
    mkdir "$staging/$platform"
    framework="$staging/$platform/IrisinKit.framework"
    ditto "$built" "$framework"
    binary="$framework/IrisinKit"

    [[ "$(lipo -archs "$binary")" == arm64 ]] || fail "$platform is $(lipo -archs "$binary"), expected arm64"
    /usr/bin/strip -xS "$binary"
    # An app compiles against the textual interface. The compiler's own module
    # only reads on this exact Xcode, and names the builder's directories.
    rm -rf -- "$framework/Modules/IrisinKit.swiftmodule/Project"
    find "$framework/Modules" -name '*.swiftmodule' -type f -delete
    codesign --force --sign - --timestamp=none "$framework"

    # Linked by an app, not by us: whatever it needs beside the system has to
    # come with the Swift package.
    while read -r library; do
        case "$library" in
            /System/Library/* | /usr/lib/* | @rpath/IrisinKit.framework/IrisinKit) ;;
            @rpath/WCDBSwift.framework/WCDBSwift) ;; # Package.swift brings it
            @rpath/libswiftCompatibility*.dylib) ;;  # Xcode copies it into the app
            *) fail "$platform links $library, which no app has" ;;
        esac
    done < <(otool -L "$binary" | tail -n +2 | awk '{ print $1 }')

    # icli is private API for the root helper. Nothing here may carry it.
    if nm "$binary" 2>/dev/null | grep -q 'IcliKit'; then
        fail "$platform contains icli"
    fi
    # Its own module and nothing else, or an app that links one of the same
    # packages gets two definitions of every symbol.
    foreign="$(nm -gU "$binary" | awk '{ print $NF }' | grep -v 'IrisinKit' || true)"
    [[ -z "$foreign" ]] || fail "$platform exports symbols that are not IrisinKit's: $(head -5 <<<"$foreign")"

    interface="$(find "$framework/Modules/IrisinKit.swiftmodule" -name '*.swiftinterface' ! -name '*.private.*')"
    [[ -n "$interface" ]] || fail "$platform has no Swift interface"
    imports="$(grep -E '^(@.* )?(public )?import ' "$interface" | awk '{ print $NF }' | sort -u)"
    for module in $imports; do
        case "$module" in
            Foundation | Swift | UIKit | _Concurrency | _StringProcessing | _SwiftConcurrencyShims | DeveloperToolsSupport) ;;
            *) fail "the interface imports $module, which an app does not have" ;;
        esac
    done

    for resource in Licenses.json default-list-iphoneos-arm64e-lite.plist en.lproj zh-Hans.lproj Assets.car \
        AlertController_AlertController.bundle Litext_Litext.bundle; do
        [[ -e "$framework/$resource" ]] || fail "$platform is missing $resource"
    done
    [[ "$(plutil -extract CFBundleShortVersionString raw "$framework/Info.plist")" == "$version" ]] \
        || fail "$platform is not version $version"
    if grep -raqF "$HOME/" "$framework"; then
        fail "$platform names a file in the builder's home directory: $(grep -ralF "$HOME/" "$framework" | head -3)"
    fi
    arguments+=(-framework "$framework")
done

mkdir -p "$output"
output="$(cd "$output" && pwd)"
rm -rf -- "${output:?}/IrisinKit.xcframework" "${output:?}/IrisinKit.xcframework.zip"
xcodebuild -create-xcframework "${arguments[@]}" -output "$output/IrisinKit.xcframework" >/dev/null
(cd "$output" && ditto -c -k --keepParent --norsrc IrisinKit.xcframework IrisinKit.xcframework.zip)
echo "ok: $output/IrisinKit.xcframework.zip"
echo "checksum: $(shasum -a 256 "$output/IrisinKit.xcframework.zip" | awk '{ print $1 }')"
