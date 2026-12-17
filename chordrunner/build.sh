#!/bin/sh
set -eu
cd "$(dirname "$0")"
out=build
app="$out/ChordRunner.app"
helper="$out/ChordRunnerHelper.app"
agent="$out/ChordRunnerAgent"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$helper/Contents/MacOS" "$out/ChordRunner.iconset"

# Run tests as the login user before building the installable components.
/usr/bin/python3 -IB -m unittest discover -s tests -v
xcrun swiftc -warnings-as-errors Shortcut.swift Settings.swift tests/ShortcutTests.swift -o "$out/shortcut-tests"
"$out/shortcut-tests"
xcrun swiftc -warnings-as-errors Shortcut.swift Link.swift Settings.swift agent/Runner.swift tests/RunnerTests.swift -o "$out/runner-tests"
"$out/runner-tests"
xcrun swiftc -warnings-as-errors Shortcut.swift ui/Recorder.swift tests/RecorderTests.swift -o "$out/recorder-tests"
"$out/recorder-tests"

xcrun swiftc -warnings-as-errors -O Shortcut.swift Link.swift Settings.swift agent/*.swift -o "$agent"
xcrun swiftc -warnings-as-errors -O Shortcut.swift Link.swift Keyboard.swift daemon/main.swift -o "$helper/Contents/MacOS/ChordRunnerHelper"
xcrun swiftc -parse-as-library -warnings-as-errors -O Shortcut.swift Settings.swift ui/*.swift -o "$app/Contents/MacOS/ChordRunner"

xcrun swift Icon.swift "$out/ChordRunner.iconset"
iconutil -c icns "$out/ChordRunner.iconset" -o "$app/Contents/Resources/ChordRunner.icns"
install -m 755 bin/chordrunner "$app/Contents/Resources/chordrunner"
install -m 644 ui/Info.plist "$app/Contents/Info.plist"
install -m 644 daemon/Info.plist "$helper/Contents/Info.plist"
for item in "$helper" "$agent" "$app"; do
    codesign --force --options runtime --sign - "$item"
    codesign --verify --strict "$item"
done
/usr/bin/python3 -IB tests/verify_build.py
