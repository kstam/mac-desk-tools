#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=build
app="$out/ChordRunner.app"
helper="$app/Contents/Helpers/ChordRunnerHelper.app"
agent="$app/Contents/Helpers/ChordRunnerAgent"
# Keep obsolete service definitions out of incremental builds.
if [ -L "$out" ] || [ -L "$app" ]; then
    echo "Unexpected symlink in build path" >&2
    exit 1
fi
rm -rf "$app"
mkdir -p "$helper/Contents/Resources" "$app/Contents/MacOS" "$app/Contents/Resources" "$helper/Contents/MacOS" "$out/ChordRunner.iconset"

# Run tests as the login user before building the installable components.
/usr/bin/python3 -IB -m unittest discover -s tests -v
xcrun swiftc -warnings-as-errors Shortcut.swift Settings.swift tests/ShortcutTests.swift -o "$out/shortcut-tests"
"$out/shortcut-tests"
xcrun swiftc -warnings-as-errors Shortcut.swift Link.swift Settings.swift RecordingLock.swift agent/Runner.swift tests/RunnerTests.swift -o "$out/runner-tests"
"$out/runner-tests"
xcrun swiftc -warnings-as-errors Shortcut.swift ui/Recorder.swift tests/RecorderTests.swift -o "$out/recorder-tests"
"$out/recorder-tests"

xcrun swiftc -warnings-as-errors -O Shortcut.swift Link.swift Settings.swift RecordingLock.swift agent/*.swift -o "$agent"
xcrun swiftc -warnings-as-errors -O Shortcut.swift Link.swift Keyboard.swift daemon/main.swift -o "$helper/Contents/MacOS/ChordRunnerHelper"
xcrun swiftc -parse-as-library -warnings-as-errors -O Shortcut.swift Settings.swift RecordingLock.swift ui/*.swift -o "$app/Contents/MacOS/ChordRunner"

xcrun swift Icon.swift "$out/ChordRunner.iconset"
iconutil -c icns "$out/ChordRunner.iconset" -o "$app/Contents/Resources/ChordRunner.icns"
install -m 644 "$app/Contents/Resources/ChordRunner.icns" "$helper/Contents/Resources/ChordRunner.icns"
/usr/bin/python3 -IB package.py "$app"
install -m 755 bin/chordrunner "$app/Contents/Resources/chordrunner"
install -m 644 ui/Info.plist "$app/Contents/Info.plist"
install -m 644 daemon/Info.plist "$helper/Contents/Info.plist"
identity=${CHORDRUNNER_SIGN_IDENTITY:--}
codesign --force --options runtime --sign "$identity" "$helper"
codesign --force --options runtime --identifier local.chordrunner.login-agent --sign "$identity" "$agent"
codesign --force --options runtime --sign "$identity" "$app"
for item in "$helper" "$agent" "$app"; do
    codesign --verify --strict "$item"
done
/usr/bin/python3 -IB tests/verify_build.py
