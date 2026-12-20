import Foundation

struct Shortcut {
    let key: UInt32
    let modifiers: UInt32
    static let capsLock: UInt32 = 0x39
    var supportsHyper: Bool { modifiers == 15 }
    private(set) var hyperUsage: UInt32?
    var usages: [UInt32] {
        Array(0xe0...0xe7) + [key] + (hyperUsage == Self.capsLock ? [Self.capsLock] : [])
    }

    // The login agent may enable one physical alternative for a four-modifier
    // binding. Never let an XPC argument subscribe the helper to another letter.
    mutating func selectHyper(_ usage: UInt32) {
        hyperUsage = supportsHyper && (usage == Self.capsLock || (0xe0...0xe7).contains(usage)) ? usage : nil
    }

    enum Match { case physical, hyper }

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
        private var hyperHeld = false

        mutating func resetHyper() { hyperHeld = false }

        mutating func update(_ shortcut: Shortcut, _ usage: UInt32, down: Bool) -> Match? {
            if usage == shortcut.hyperUsage { hyperHeld = down }
            if (0xe0...0xe7).contains(usage) {
                let bit: UInt32 = 1 << (usage - 0xe0)
                if down { held |= bit } else { held &= ~bit }
            } else if usage == shortcut.key {
                defer { pressed = down }
                guard down && !pressed else { return nil }
                if (held & 15 | held >> 4) == shortcut.modifiers { return .physical }
                if hyperHeld, let source = shortcut.hyperUsage {
                    let expected: UInt32 = source == Shortcut.capsLock ? 0 : 1 << (source - 0xe0)
                    if held == expected { return .hyper }
                }
            }
            return nil
        }
    }
}

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}
