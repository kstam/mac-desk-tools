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
        func recorded(_ source: HyperKey, _ sides: Int32) -> String? {
            let input = CGEventFlags(rawValue: UInt64(sides) | source.side)
            let mapped = source.apply(to: input, capsHeld: source == .caps, capsLocked: false)
            return Recorder.chord(kVK_ANSI_J, NSEvent.ModifierFlags(rawValue: UInt(mapped.rawValue)))
        }
        for source in HyperKey.choices { precondition(recorded(source, 0) == nil) }
        precondition(recorded(.caps, NX_DEVICELCTLKEYMASK | NX_DEVICERCMDKEYMASK) == "ctrl+cmd+j")
        let left = NX_DEVICELCTLKEYMASK | NX_DEVICELALTKEYMASK | NX_DEVICELSHIFTKEYMASK | NX_DEVICELCMDKEYMASK
        let right = NX_DEVICERCTLKEYMASK | NX_DEVICERALTKEYMASK | NX_DEVICERSHIFTKEYMASK | NX_DEVICERCMDKEYMASK
        for sides in [left, right] { precondition(recorded(.caps, sides) == "ctrl+opt+shift+cmd+j") }
        print("Script recorder ignores synthesized Hyper Key modifiers")
        print("All 36 key positions, modifier checks and display checks passed")
    }
}
