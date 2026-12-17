import AppKit
import Carbon.HIToolbox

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
        print("All 36 key positions, modifier checks and display checks passed")
    }
}
