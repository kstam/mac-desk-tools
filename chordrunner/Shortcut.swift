import Foundation

struct Shortcut {
    let key: UInt32
    let modifiers: UInt32
    var usages: [UInt32] { Array(0xe0...0xe7) + [key] }

    init?(_ text: String) {
        guard text.utf8.count <= 64 else { return nil }
        var parts = text.lowercased().components(separatedBy: "+")
        let name = parts.removeLast()
        let keys = Array("abcdefghijklmnopqrstuvwxyz1234567890").map(String.init)
        guard let index = keys.firstIndex(of: name) else { return nil }
        let bits: [String: UInt32] = ["ctrl": 1, "shift": 2, "opt": 4, "cmd": 8]
        var mask: UInt32 = 0
        for part in parts {
            guard let bit = bits[part], mask & bit == 0 else { return nil }
            mask |= bit
        }
        // Never subscribe to a bare key or a normal typing combination.
        guard mask.nonzeroBitCount >= 2, mask & 9 != 0 else { return nil }
        modifiers = mask
        key = UInt32(index + 4)
    }

    struct State {
        private var held: UInt32 = 0
        private var pressed = false

        mutating func update(_ shortcut: Shortcut, _ usage: UInt32, down: Bool) -> Bool {
            if (0xe0...0xe7).contains(usage) {
                let bit: UInt32 = 1 << (usage - 0xe0)
                if down { held |= bit } else { held &= ~bit }
            } else if usage == shortcut.key {
                defer { pressed = down }
                return down && !pressed && (held & 15 | held >> 4) == shortcut.modifiers
            }
            return false
        }
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
