#!/bin/sh
# Create the Finder disk image and verify the signed copy inside it.
set -eu
cd "$(dirname "$0")"
case "${CHORDRUNNER_SIGN_IDENTITY:-}" in
    ''|-) echo "Set CHORDRUNNER_SIGN_IDENTITY to the signing certificate fingerprint." >&2; exit 1 ;;
esac
command -v uvx >/dev/null || { echo 'Install uv on the packaging Mac for dmgbuild.' >&2; exit 1; }
./build.sh
app=build/ChordRunner.app
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
number=$(/usr/bin/plutil -extract CFBundleVersion raw "$app/Contents/Info.plist")
archive="ChordRunner-$version-$number-$(uname -m).dmg"
temp=$(mktemp -d "$PWD/build/package.XXXXXXXX")
volume="$temp/volume"
cleanup() {
    if [ -d "$volume" ]; then
        /usr/bin/hdiutil detach "$volume" || return 1
    fi
    rm -rf "$temp"
}
trap cleanup EXIT
xcrun swift DiskImage.swift
uvx --from dmgbuild==1.6.7 dmgbuild -s dmg.py ChordRunner "$temp/$archive"
/usr/bin/codesign --sign "$CHORDRUNNER_SIGN_IDENTITY" --identifier local.chordrunner.diskimage "$temp/$archive"
/usr/bin/codesign --verify --strict -R='anchor apple generic' "$temp/$archive"
/usr/bin/hdiutil verify "$temp/$archive" >/dev/null
/usr/bin/hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$volume" "$temp/$archive" >/dev/null
test "$(readlink "$volume/Applications")" = /Applications
test -f "$volume/.DS_Store"
/usr/bin/diff -qr "$app" "$volume/ChordRunner.app"
for component in . Contents/Helpers/ChordRunnerHelper.app Contents/Helpers/ChordRunnerAgent; do
    /usr/bin/codesign --verify --strict -R='anchor apple generic' "$volume/ChordRunner.app/$component"
done
"$volume/ChordRunner.app/Contents/Resources/chordrunner" verify
/usr/bin/hdiutil detach "$volume" >/dev/null
/bin/mv -f "$temp/$archive" "build/$archive"
/usr/bin/shasum -a 256 "build/$archive"
