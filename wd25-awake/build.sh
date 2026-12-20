#!/bin/sh
set -eu
cd "$(dirname "$0")"
umask 022
case "$#:${1:-}" in
    0:) identity=- ;;
    1:--local) identity=${WD25_AWAKE_SIGN_IDENTITY:--} ;;
    *) echo 'Usage: ./build.sh [--local]' >&2; exit 1 ;;
esac
[ ! -L build ] || exit 1
mkdir -p build
out=$(mktemp -d "$PWD/build/check.XXXXXXXX")
trap 'rm -rf "$out"' EXIT
target="$(uname -m)-apple-macosx14.0"
xcrun swiftc -target "$target" -warnings-as-errors Policy.swift Control.swift tests/Tests.swift -o "$out/tests"
"$out/tests"
xcrun swiftc -target "$target" -warnings-as-errors -O Policy.swift Control.swift Monitor.swift main.swift -o "$out/local.wd25.awake"
/usr/bin/codesign --force --options runtime --sign "$identity" --identifier local.wd25.awake "$out/local.wd25.awake"
/usr/bin/python3 -IB tests/installer.py
/usr/bin/python3 -IB package.py "$out" "$@"
