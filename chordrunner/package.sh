#!/bin/sh
# Release packages need two separate Developer ID certificates from one team.
set -eu
umask 022
cd "$(dirname "$0")"
case "${1:-}" in
    ''|--packages-only) ;;
    *) echo "Usage: ./package.sh [--packages-only]" >&2; exit 1 ;;
esac
case "${CHORDRUNNER_SIGN_IDENTITY:-}" in
    ''|-) echo 'Set CHORDRUNNER_SIGN_IDENTITY to the Developer ID Application identity.' >&2; exit 1 ;;
esac
case "${CHORDRUNNER_INSTALLER_IDENTITY:-}" in
    ''|-) echo 'Set CHORDRUNNER_INSTALLER_IDENTITY to the Developer ID Installer identity.' >&2; exit 1 ;;
esac

./build.sh
temp=$(mktemp -d "$PWD/build/package.XXXXXXXX")
volume="$temp/volume"
cleanup() {
    if [ -d "$volume" ]; then
        /usr/bin/hdiutil detach "$volume" || return 1
    fi
    rm -rf "$temp"
}
trap cleanup EXIT
/usr/bin/python3 -IB installer/packages.py --release "$temp"
if [ "${1:-}" = --packages-only ]; then
    /bin/mv -f "$temp/Install ChordRunner.pkg" "$temp/Remove ChordRunner.pkg" build/
    exit 0
fi
command -v uvx >/dev/null || { echo 'Install uv on the packaging Mac for dmgbuild.' >&2; exit 1; }
info=build/ChordRunner.app/Contents/Info.plist
version=$(/usr/bin/plutil -extract CFBundleShortVersionString raw "$info")
number=$(/usr/bin/plutil -extract CFBundleVersion raw "$info")
archive="ChordRunner-$version-$number-$(uname -m).dmg"
xcrun swift DiskImage.swift
uvx --from dmgbuild==1.6.7 dmgbuild -s dmg.py -D "packages=$temp" ChordRunner "$temp/$archive"
/usr/bin/codesign --timestamp --sign "$CHORDRUNNER_SIGN_IDENTITY" --identifier local.chordrunner.diskimage "$temp/$archive"
/usr/bin/codesign --verify --strict -R='anchor apple generic' "$temp/$archive"
/usr/bin/hdiutil verify "$temp/$archive" >/dev/null
/usr/bin/hdiutil attach -readonly -nobrowse -noautoopen -mountpoint "$volume" "$temp/$archive" >/dev/null
test -f "$volume/.DS_Store"
for pkg in "Install ChordRunner.pkg" "Remove ChordRunner.pkg"; do
    /usr/bin/cmp "$temp/$pkg" "$volume/$pkg"
    /usr/sbin/pkgutil --check-signature "$volume/$pkg" >/dev/null
done
/usr/bin/hdiutil detach "$volume" >/dev/null
/bin/mv -f "$temp/$archive" "build/$archive"
cd build
/usr/bin/shasum -a 256 "$archive" > "$archive.sha256"
cat "$archive.sha256"
