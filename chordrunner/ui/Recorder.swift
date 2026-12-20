import AppKit
import Carbon.HIToolbox

// NSEvent key codes are physical positions. Map them to the same ANSI
// positions as the USB detector, regardless of the active input source.
enum Recorder {
    static let keys = [
        kVK_ANSI_A, kVK_ANSI_B, kVK_ANSI_C, kVK_ANSI_D, kVK_ANSI_E, kVK_ANSI_F,
        kVK_ANSI_G, kVK_ANSI_H, kVK_ANSI_I, kVK_ANSI_J, kVK_ANSI_K, kVK_ANSI_L,
        kVK_ANSI_M, kVK_ANSI_N, kVK_ANSI_O, kVK_ANSI_P, kVK_ANSI_Q, kVK_ANSI_R,
        kVK_ANSI_S, kVK_ANSI_T, kVK_ANSI_U, kVK_ANSI_V, kVK_ANSI_W, kVK_ANSI_X,
        kVK_ANSI_Y, kVK_ANSI_Z, kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4,
        kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0
    ]
    static let modifiers: [(NSEvent.ModifierFlags, String, String)] = [
        (.control, "ctrl", "⌃"), (.option, "opt", "⌥"), (.shift, "shift", "⇧"), (.command, "cmd", "⌘")
    ]

    // Save the shortcut as seen by apps. The USB detector independently
    // checks that the physical keys for this binding came from one keyboard.
    static func chord(_ code: Int, _ flags: NSEvent.ModifierFlags) -> String? {
        guard let index = keys.firstIndex(of: code), !flags.contains(.function) else { return nil }
        let parts = modifiers.compactMap { flags.contains($0.0) ? $0.1 : nil }
        let result = (parts + [String(Array("abcdefghijklmnopqrstuvwxyz1234567890")[index])]).joined(separator: "+")
        return Shortcut(result) == nil ? nil : result
    }

    static func display(_ chord: String) -> String {
        let parts = chord.lowercased().components(separatedBy: "+")
        guard Shortcut(chord) != nil, let key = parts.last else { return "Record shortcut" }
        return modifiers.compactMap { parts.contains($0.1) ? $0.2 : nil }.joined() + key.uppercased()
    }
}
