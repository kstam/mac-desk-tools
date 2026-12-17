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
                precondition(!state.update(chord, UInt32(224 + bit), down: true))
            }
            let expected = (mask & 15 | mask >> 4) == 13
            precondition(!state.update(chord, 14, down: true))
            precondition(state.update(chord, 13, down: true) == expected)
            precondition(!state.update(chord, 13, down: true))
            precondition(!state.update(chord, 13, down: false))
            precondition(state.update(chord, 13, down: true) == expected)
            for key in chord.usages { precondition(!state.update(chord, key, down: false)) }
            precondition(!state.update(chord, 13, down: true))
        }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("config.json")
        let script = dir.appendingPathComponent("a script $(not shell)")
        try Data("#!/bin/sh\nexit 0\n".utf8).write(to: script)
        let good = Settings(shortcut: "ctrl+opt+cmd+j", script: script.path)
        precondition((try? good.validate()) == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: script.path)
        try good.save(file)
        precondition((try? Settings.read(file)) == good)
        for path in ["relative", dir.path, "/missing-file", script.path + "\0"] {
            precondition((try? Settings(shortcut: good.shortcut, script: path).save(file)) == nil)
        }
        precondition((try? Settings.read(file)) == good)
        try Data(#"{"script":"/bin/true","shortcut":"ctrl+cmd+j","extra":1}"#.utf8).write(to: file)
        precondition((try? Settings.read(file)) == nil)
        print("Shortcut, repeat suppression and config checks passed")
    }
}
