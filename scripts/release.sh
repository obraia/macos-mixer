#!/bin/bash
# Builds build/Mixer-<version>.dmg for a GitHub release and checks it. Publishes nothing.
#
# To make a release:
#   1. Raise the version (and the build number) of the mixer target in Xcode, commit, and push.
#   2. Run scripts/release.sh.
#   3. Run the "gh release create" command that it prints.
#
# The app gets an ad-hoc signature, so macOS blocks its first launch on other Macs.
# Avoiding that takes a Developer ID certificate and notarization.
set -euo pipefail

fail() { echo "error: $*" >&2; exit 1; }

# Runs a command quietly. If it fails, shows what it printed and stops.
quietly() {
    if ! "$@" >"$work/last.log" 2>&1; then
        grep "error:" "$work/last.log" >&2 || tail -20 "$work/last.log" >&2
        fail "$1 failed"
    fi
}

cd "$(dirname "$0")/.."
root=$PWD

[[ -z $(git status --porcelain) ]] || fail "there are uncommitted changes"

version=$(xcodebuild -project mixer.xcodeproj -scheme mixer -configuration Release -showBuildSettings 2>/dev/null |
    awk '$1 == "MARKETING_VERSION" { print $3; exit }')
[[ -n $version ]] || fail "could not read the version from the project"

tags=$(git ls-remote --tags origin) || fail "could not reach the origin remote"
! grep -q "refs/tags/v$version$" <<<"$tags" || fail "v$version is already released: raise the version in Xcode"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

echo "Building Mixer $version..."
quietly xcodebuild -project mixer.xcodeproj -scheme mixer -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$work/DerivedData" \
    ARCHS="arm64 x86_64" ONLY_ACTIVE_ARCH=NO \
    CODE_SIGN_IDENTITY=- \
    build

mkdir "$work/dmg"
app=$work/dmg/Mixer.app
binary=$app/Contents/MacOS/Mixer
ditto "$work/DerivedData/Build/Products/Release/Mixer.app" "$app"

# Debug symbols contain the paths of this Mac, and Xcode lets debuggers attach to local builds.
# Removing both breaks the signature, so sign again.
quietly codesign -d --entitlements "$work/entitlements.plist" --xml "$app"
plutil -remove 'com\.apple\.security\.get-task-allow' "$work/entitlements.plist" >/dev/null 2>&1 || true
quietly strip -S -x "$binary"
quietly codesign --force --sign - --options runtime --entitlements "$work/entitlements.plist" "$app"

echo "Checking..."
codesign --verify --deep --strict "$app" || fail "the signature is not valid"
lipo "$binary" -verify_arch arm64 x86_64 || fail "the app is not universal"
entitlements=$(codesign -d --entitlements - --xml "$app" 2>/dev/null)
for key in com.apple.security.app-sandbox com.apple.security.device.audio-input; do
    [[ $entitlements == *"$key"* ]] || fail "missing entitlement: $key"
done
[[ $entitlements != *get-task-allow* ]] || fail "the app allows debugging"
! LC_ALL=C grep -rqaF -e "$root" -e "$HOME" -e "$work" "$app" || fail "the app contains paths from this Mac"

ln -s /Applications "$work/dmg/Applications"
mkdir -p build
dmg=build/Mixer-$version.dmg
quietly hdiutil create -ov -volname Mixer -srcfolder "$work/dmg" -format UDZO "$dmg"

cat <<END

Created $dmg ($(du -h "$dmg" | awk '{ print $1 }'))
SHA-256 $(shasum -a 256 "$dmg" | awk '{ print $1 }')

Test it, then publish it with:
  gh release create v$version $dmg --target $(git rev-parse HEAD) --title "Mixer $version" --generate-notes
END
