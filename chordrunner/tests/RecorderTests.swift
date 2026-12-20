import AppKit
import Carbon.HIToolbox
import IOKit.hidsystem

@main
enum RecorderTests {
    static func main() {
        let flags: NSEvent.ModifierFlags = [.control, .option, .command]
        let names = Array("abcdefghijklmnopqrstuvwxyz1234567890")
        precondition(Set(Recorder.keys).count == names.count)
        for (index, code) in Recorder.keys.enumerated() {
            let name = "ctrl+opt+cmd+" + String(names[index])
            precondition(Recorder.chord(code, flags) == name)
            precondition(Shortcut(name)?.key == UInt32(index + 4))
            precondition(Recorder.display(name) == "⌃⌥⌘" + String(names[index]).uppercased())
        }
        precondition(Recorder.chord(kVK_ANSI_J, flags.union(.capsLock)) == "ctrl+opt+cmd+j")
        precondition(Recorder.chord(kVK_ANSI_K, [.control, .shift]) == "ctrl+shift+k")
        precondition(Recorder.chord(kVK_ANSI_K, [.shift, .option]) == nil)
        precondition(Recorder.chord(kVK_ANSI_J, [.control]) == nil)
        precondition(Recorder.chord(kVK_Escape, flags) == nil)
        precondition(Recorder.chord(kVK_F1, flags) == nil)
        precondition(Recorder.display("CMD+SHIFT+CTRL+K") == "⌃⇧⌘K")
        func recorded(_ source: HyperKey, _ extra: CGEventFlags = []) -> String? {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_K), keyDown: true)!
            let flags: [CGEventFlags] = [.maskControl, .maskShift, .maskAlternate, .maskCommand]
            let physical = source == .caps ? .maskAlphaShift : flags[Int(source.usage - 0xe0) % 4]
            event.flags = CGEventFlags(rawValue: source.side).union(physical).union(extra)
            var keys = [NSEvent]()
            func receive(_ output: CGEvent) {
                if output.type == .keyDown { keys.append(NSEvent(cgEvent: output)!) }
            }
            let posted = source.forwardChord(event, capsHeld: source == .caps, capsLocked: false, post: receive)
            if !posted { receive(event) }
            precondition(keys.count == 1 && !keys[0].modifierFlags.contains(.capsLock))
            return Recorder.chord(Int(keys[0].keyCode), keys[0].modifierFlags)
        }
        let binding = "ctrl+opt+shift+cmd+k"
        for source in HyperKey.choices {
            let recordedChord = recorded(source)
            precondition(recordedChord == binding)
            var shortcut = Shortcut(recordedChord!)!
            precondition(shortcut.key == 14 && !shortcut.usages.contains(0x39))
            shortcut.selectHyper(source.usage)
            precondition(shortcut.usages.contains(source.usage))
            precondition(shortcut.usages.contains(0x39) == (source == .caps))
            var keyboard = Shortcut.State(), other = Shortcut.State()
            precondition(keyboard.update(shortcut, source.usage, down: true) == nil)
            precondition(other.update(shortcut, 14, down: true) == nil)
            precondition(keyboard.update(shortcut, 13, down: true) == nil)
            precondition(keyboard.update(shortcut, 14, down: true) == .hyper)
            precondition(keyboard.update(shortcut, 14, down: true) == nil)
            precondition(keyboard.update(shortcut, 14, down: false) == nil)
            precondition(keyboard.update(shortcut, source.usage, down: false) == nil)
            precondition(keyboard.update(shortcut, 14, down: true) == nil)

            // A partial modifier combination cannot become a lock-screen trigger.
            var extra = Shortcut.State()
            let additional: UInt32 = source.usage == 0xe0 ? 0xe1 : 0xe0
            precondition(extra.update(shortcut, source.usage, down: true) == nil)
            precondition(extra.update(shortcut, additional, down: true) == nil)
            precondition(extra.update(shortcut, 14, down: true) == nil)

            // Other source keys (including the opposite side) never substitute.
            for wrong in HyperKey.choices where wrong != source {
                var unrelated = Shortcut.State()
                precondition(unrelated.update(shortcut, wrong.usage, down: true) == nil)
                precondition(unrelated.update(shortcut, 14, down: true) == nil)
            }
            // A complete physical chord takes precedence even if Hyper is paused.
            var physical = Shortcut.State()
            for usage: UInt32 in 0xe0...0xe3 {
                precondition(physical.update(shortcut, usage, down: true) == nil)
            }
            precondition(physical.update(shortcut, 14, down: true) == .physical)
        }
        let held = CGEventFlags(rawValue: UInt64(NX_DEVICELCTLKEYMASK | NX_DEVICERCMDKEYMASK))
        precondition(recorded(.caps, held.union([.maskControl, .maskCommand])) == binding)
        print("Hyper + K recorder and per-device USB matches passed for all nine sources")
        print("All 36 key positions, modifier checks and display checks passed")
    }
}
