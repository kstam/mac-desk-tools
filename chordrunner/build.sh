#!/bin/sh
set -eu
umask 022
cd "$(dirname "$0")"
if [ "$#" -gt 1 ] || { [ "$#" -eq 1 ] && [ "$1" != --local-test ]; }; then
    echo 'Usage: ./build.sh [--local-test]' >&2
    exit 1
fi
identity=${CHORDRUNNER_SIGN_IDENTITY:-}
if [ "${1:-}" = --local-test ]; then
    if [ -z "$identity" ]; then
        identity=$(/usr/bin/python3 -IB local_signing.py resolve)
    fi
    if [ "$identity" = "-" ]; then
        echo 'Ad hoc signing can prevent updates. For a stable local identity run ./bin/chordrunner setup-signing once.' >&2
    fi
fi
identity=${identity:--}
out=build
target="$(uname -m)-apple-macosx14.0"
app="$out/ChordRunner.app"
helper="$app/Contents/Helpers/ChordRunnerHelper.app"
agent="$app/Contents/Helpers/ChordRunnerAgent"
hyper="$app/Contents/Helpers/ChordRunnerHyperKey.app"
# Keep obsolete service definitions out of incremental builds.
if [ -L "$out" ] || [ -L "$app" ]; then
    echo "Unexpected symlink in build path" >&2
    exit 1
fi
rm -rf "$app"
mkdir -p "$hyper/Contents/MacOS" "$hyper/Contents/Resources" "$helper/Contents/Resources" "$app/Contents/MacOS" "$app/Contents/Resources" "$helper/Contents/MacOS" "$out/ChordRunner.iconset"

# Run tests as the login user before building the installable components.
/usr/bin/python3 -IB -m unittest discover -s tests -v
xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift ScriptTrust.swift Settings.swift tests/ShortcutTests.swift -o "$out/shortcut-tests"
"$out/shortcut-tests"
xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift ScriptTrust.swift tests/ScriptTrustTests.swift -o "$out/script-trust-tests"
"$out/script-trust-tests"
xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift HyperKey.swift hyper/HyperChord.swift hyper/CapsLock.swift hyper/EventAccess.swift ui/PermissionGuide.swift ui/HyperGuide.swift tests/HyperTests.swift -o "$out/hyper-tests"
"$out/hyper-tests"
for suite in Runner HyperBinding; do
    xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift HyperKey.swift Link.swift ScriptTrust.swift Settings.swift \
        ListenerReport.swift RecordingLock.swift agent/HyperBinding.swift agent/Runner.swift "tests/${suite}Tests.swift" -o "$out/${suite}-tests"
    "$out/${suite}-tests"
done
xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift HyperKey.swift hyper/HyperChord.swift ui/Recorder.swift tests/RecorderTests.swift -o "$out/recorder-tests"
"$out/recorder-tests"

xcrun swiftc -target "$target" -warnings-as-errors Owner.swift ui/Receipt.swift ui/Layout.swift Command.swift Shortcut.swift tests/InstallerCheckTests.swift -o "$out/installer-check-tests"
"$out/installer-check-tests"
xcrun swiftc -target "$target" -warnings-as-errors ui/Control.swift tests/ControlTests.swift -o "$out/control-tests"
"$out/control-tests"
xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift ScriptTrust.swift Settings.swift RecordingLock.swift Command.swift KeyboardStatus.swift Owner.swift ui/Layout.swift ui/Receipt.swift ui/Control.swift ListenerReport.swift ui/ListenerJobs.swift ui/Editor.swift ui/Recorder.swift tests/SetupTests.swift -o "$out/setup-tests"
"$out/setup-tests"

xcrun swiftc -target "$target" -warnings-as-errors -O Shortcut.swift HyperKey.swift KeyboardStatus.swift Link.swift ScriptTrust.swift Settings.swift ListenerReport.swift RecordingLock.swift agent/*.swift -o "$agent"
xcrun swiftc -target "$target" -warnings-as-errors -O Shortcut.swift Link.swift Keyboard.swift Owner.swift daemon/main.swift -o "$helper/Contents/MacOS/ChordRunnerHelper"
xcrun swiftc -target "$target" -warnings-as-errors -O Shortcut.swift Owner.swift HyperKey.swift hyper/*.swift -o "$hyper/Contents/MacOS/ChordRunnerHyperKey"
xcrun swiftc -target "$target" -parse-as-library HyperKey.swift -warnings-as-errors -O Shortcut.swift ScriptTrust.swift Settings.swift RecordingLock.swift Command.swift KeyboardStatus.swift Owner.swift ListenerReport.swift ui/*.swift -o "$app/Contents/MacOS/ChordRunner"

xcrun swift Icon.swift "$out/ChordRunner.iconset"
iconutil -c icns "$out/ChordRunner.iconset" -o "$app/Contents/Resources/ChordRunner.icns"
install -m 644 "$app/Contents/Resources/ChordRunner.icns" "$helper/Contents/Resources/ChordRunner.icns"
install -m 644 hyper/Info.plist "$hyper/Contents/Info.plist"
install -m 644 "$app/Contents/Resources/ChordRunner.icns" "$hyper/Contents/Resources/ChordRunner.icns"
install -m 755 ui/chordrunner "$app/Contents/Resources/chordrunner"
install -m 644 ui/Info.plist "$app/Contents/Info.plist"
install -m 644 daemon/Info.plist "$helper/Contents/Info.plist"
xcrun swiftc -target "$target" -warnings-as-errors -O Command.swift Shortcut.swift Owner.swift ui/Layout.swift ui/Receipt.swift ui/RemovalPackage.swift installer/*.swift -o "$out/InstallerPolicy"
codesign --force --options runtime --identifier local.chordrunner.installer-policy --sign "$identity" "$out/InstallerPolicy"
codesign --force --options runtime --sign "$identity" "$hyper"
codesign --force --options runtime --sign "$identity" "$helper"
codesign --force --options runtime --identifier local.chordrunner.login-agent --sign "$identity" "$agent"
# Bind each launch definition to the signed service before sealing the app.
/usr/bin/python3 -IB package.py "$app"
codesign --force --options runtime --sign "$identity" "$app"
for item in "$out/InstallerPolicy" "$helper" "$agent" "$hyper" "$app"; do
    codesign --verify --strict "$item"
done
/usr/bin/python3 -IB tests/verify_build.py
xcrun swiftc -target "$target" -warnings-as-errors Shortcut.swift ScriptTrust.swift Settings.swift Command.swift KeyboardStatus.swift Owner.swift installer/PackagePolicy.swift ui/Layout.swift ui/Receipt.swift ui/RemovalPackage.swift ui/Installer.swift ListenerReport.swift ui/ListenerJobs.swift ui/Management.swift HyperKey.swift ui/HyperService.swift tests/ManagementTests.swift -o "$out/management-tests"
"$out/management-tests" "$app"
/usr/bin/python3 -IB installer/packages.py --check "$@"
