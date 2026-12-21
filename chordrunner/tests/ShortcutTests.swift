import Foundation
@main
enum Checks {
    static func main() throws {
        for bad in ["", "k", "ctrl+k", "shift+opt+j", "cmd+cmd+j", "cmd+alt+j", "cmd+opt+ab",
                    "ctrl++j", "cmd+opt+/", "ctrl+cmd+0+1"] {
            precondition(Shortcut(bad) == nil)
        }
        let chord = Shortcut("ctrl+opt+cmd+j")!
        precondition(chord.key == 13 && !chord.usages.contains(14))
        precondition(Shortcut("shift+CMD+0")?.key == 39)
        for mask in 0..<256 {
            var state = Shortcut.State()
            for bit in 0..<8 where mask & (1 << bit) != 0 {
                precondition(state.update(chord, UInt32(224 + bit), down: true) == nil)
            }
            let expected: Shortcut.Match? = (mask & 15 | mask >> 4) == 13 ? .physical : nil
            precondition(state.update(chord, 14, down: true) == nil)
            precondition(state.update(chord, 13, down: true) == expected)
            precondition(state.update(chord, 13, down: true) == nil)
            precondition(state.update(chord, 13, down: false) == nil)
            precondition(state.update(chord, 13, down: true) == expected)
            for key in chord.usages { precondition(state.update(chord, key, down: false) == nil) }
            precondition(state.update(chord, 13, down: true) == nil)
        }
        var ordinary = chord
        ordinary.selectHyper(0x39)
        precondition(ordinary.hyperUsage == nil && ordinary.usages == chord.usages)
        var four = Shortcut("ctrl+opt+shift+cmd+k")!
        var usb = Shortcut.State()
        for invalid: UInt32 in [0, 4, 14, 0x38, 0x3a, 0xe8, .max] {
            four.selectHyper(invalid)
            precondition(four.hyperUsage == nil && four.usages.count == 9)
        }
        precondition(usb.update(four, 0x39, down: true) == nil)
        precondition(usb.update(four, 14, down: true) == nil)
        four.selectHyper(0x39)
        precondition(usb.update(four, 0x39, down: true) == nil)
        precondition(usb.update(four, 14, down: true) == nil) // already held
        precondition(usb.update(four, 14, down: false) == nil)
        usb.resetHyper()
        precondition(usb.update(four, 14, down: true) == nil)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let script = dir.appendingPathComponent("a script $(not shell)")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: script)
        let good = Settings(shortcut: "ctrl+opt+cmd+j", script: script.path)
        precondition((try? good.validate()) == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        try Settings.configure(good.shortcut, good.script, .preserve, at: file)
        let off = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as! [String: Any]
        precondition(off["approvedFingerprint"] is NSNull)
        try JSONEncoder().encode(["shortcut": good.shortcut, "script": good.script]).write(to: file)
        precondition((try? Settings.read(file)) == good)
        for path in ["relative", dir.path, "/missing-file", script.path + "\0"] {
            precondition((try? Settings(shortcut: good.shortcut, script: path).save(file)) == nil)
        }
        precondition((try? Settings.read(file)) == good)
        let pin = try ScriptTrust.fingerprint(script.path)
        guard case .allow(let joined) = try Settings.Permission(["--allow-locked=" + pin], script: script.path),
              joined == pin else { fatalError("Explicit approval was lost") }
        let reviewed = try Settings.Permission(["--allow-locked", pin], script: script.path)
        try Settings.configure(good.shortcut, script.path, reviewed, at: file)
        try Settings.configure("ctrl+cmd+k", script.path, .preserve, at: file)
        let saved = try Settings.read(file)
        precondition(saved.shortcut == "ctrl+cmd+k" && saved.approvedFingerprint == pin)

        // A save cannot promote changed bytes even with an earlier review.
        try Data("#!/bin/sh\nexit 1\n".utf8).write(to: script)
        for mode in [Settings.Permission.preserve, reviewed] {
            precondition((try? Settings.configure(good.shortcut, script.path, mode, at: file)) == nil)
            precondition((try? Settings.read(file)) == saved)
        }
        let explicit = try Settings.Permission(["--allow-locked"], script: script.path)
        try Settings.configure(good.shortcut, script.path, explicit, at: file)
        let updated = try Settings.read(file)
        precondition(updated.approvedFingerprint != nil && updated.approvedFingerprint != pin)
        try Settings.configure(good.shortcut, "/usr/bin/true", .preserve, at: file)
        let replacement = try Settings.read(file)
        precondition(replacement.approvedFingerprint == nil)
        try Settings.configure(good.shortcut, script.path, explicit, at: file)
        let missing = dir.appendingPathComponent("unavailable")
        try FileManager.default.moveItem(at: script, to: missing)
        precondition((try? Settings.configure("ctrl+cmd+k", script.path, .disallow, at: file)) == nil)
        try Settings.configure(good.shortcut, script.path, .disallow, at: file)
        try FileManager.default.moveItem(at: missing, to: script)
        precondition((try? Settings.read(file)) == good)

        for options in [["--allow"], ["--allow-locked="], ["--allow-locked", ""], ["--allow-locked", "--disallow-locked"],
                        ["--disallow-locked", pin], ["--allow-locked", pin, pin]] {
            precondition((try? Settings.Permission(options, script: script.path)) == nil)
        }
        for extra in [#""extra":1"#, #""extra":"x""#, #""approvedFingerprint":1"#,
                      #""approvedFingerprint":"abc""#, #""approvedFingerprint":true"#,
                      #""approvedFingerprint":"\#(pin)","extra":"" "#] {
            try Data(#"{"script":"/usr/bin/true","shortcut":"ctrl+cmd+j",\#(extra)}"#.utf8).write(to: file)
            precondition((try? Settings.read(file)) == nil)
            precondition((try? Settings.configure(good.shortcut, good.script, .preserve, at: file)) == nil)
        }
        try Settings.configure(good.shortcut, good.script, .disallow, at: file)
        precondition((try? Settings.read(file)) == good)
        print("Shortcut, repeat suppression and config checks passed")
    }
}
