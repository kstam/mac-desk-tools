import AppKit
import Carbon.HIToolbox

// Use the same configure operation as the CLI, independently of the checkout.
enum Control {
    static func process(_ args: [String]) -> Process {
        let task = Process()
        task.executableURL = Bundle.main.url(forResource: "chordrunner", withExtension: nil)
        task.arguments = args
        return task
    }

    static func run(_ args: [String]) async -> (Bool, String) {
        await Task.detached {
            let task = process(args)
            let pipe = Pipe()
            task.standardOutput = pipe
            task.standardError = pipe
            do {
                try task.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                task.waitUntilExit()
                return (task.terminationStatus == 0,
                        String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines))
            } catch { return (false, error.localizedDescription) }
        }.value
    }
}

@MainActor
final class Editor: ObservableObject {
    @Published var chord = "" { didSet { edited() } }
    @Published var path = "" { didSet { edited() } }
    @Published var recording = false
    @Published var busy = false
    @Published var saved = false
    @Published var conflict = false
    @Published var error: String?
    @Published var online = false
    @Published var status = "Checking…"
    @Published var detail = ""
    private var original: Data?
    private var baseline = Settings(shortcut: "", script: "")
    private var monitor: Any?
    private var pause: Pipe?
    private var draft: Settings { Settings(shortcut: chord, script: path) }
    var canSave: Bool { !busy && !recording && !conflict && !chord.isEmpty && !path.isEmpty && (draft != baseline || !online) }

    private func edited() {
        saved = false
        if !conflict { error = nil }
    }

    func load(force: Bool = false) {
        guard !busy && !recording else { return }
        let data = try? Data(contentsOf: Settings.file)
        guard force || data != original else { return }
        if !force && draft != baseline {
            conflict = true
            error = "Settings changed outside this window. Reload before saving."
            return
        }
        original = data
        conflict = false
        let value = data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        baseline = value ?? Settings(shortcut: "", script: "")
        chord = baseline.shortcut
        path = baseline.script
        if data != nil && value == nil { error = "Cannot read the saved settings. Choose both values again." }
    }

    func refresh() async {
        guard !busy && !recording else { return }
        let (running, output) = await Control.run(["status"])
        guard !busy && !recording else { return }
        load()
        detail = output.components(separatedBy: "\n").first ?? ""
        online = running && detail.hasPrefix("Listening")
        status = online ? "Listening" : "Stopped"
    }

    func save() {
        load()
        guard canSave else { return }
        do { try draft.validate() } catch { self.error = String(describing: error); return }
        busy = true
        error = nil
        status = "Applying…"
        online = false
        Task {
            let (ok, message) = await Control.run(["configure", chord, path])
            busy = false
            load(force: true)
            saved = ok
            if !ok { error = message }
            await refresh()
        }
    }

    func record() {
        guard !busy && !recording else { return }
        NSApp.activate(ignoringOtherApps: true)
        // The subprocess restores the agent on EOF, including if this app quits.
        let task = Control.process(["pause-for-recording"])
        let input = Pipe(), output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { self.error = error.localizedDescription; return }
        pause = input
        busy = true
        error = nil
        saved = false
        online = false
        status = "Pausing…"
        Task { [self] in
            let ready = await Task.detached { output.fileHandleForReading.readData(ofLength: 1) }.value
            if ready == Data([1]), pause != nil {
                busy = false
                recording = true
                status = "Paused"
                monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                    guard let self, self.recording else { return event }
                    if !event.isARepeat { self.accept(Int(event.keyCode), event.modifierFlags) }
                    return nil
                }
            } else {
                cancel()
                if ready.isEmpty { error = "Couldn’t pause the listener. Try again." }
            }
            let code = await Task.detached { task.waitUntilExit(); return task.terminationStatus }.value
            if recording { cancel() }
            busy = false
            if code != 0 && !ready.isEmpty { error = "The listener didn’t resume. Press Save to restart it." }
            await refresh()
        }
    }

    private func accept(_ key: Int, _ flags: NSEvent.ModifierFlags) {
        if key == kVK_Escape { cancel(); return }
        guard let next = Recorder.chord(key, flags) else {
            error = "Use a letter or digit with two or more modifiers, including Control or Command."
            return
        }
        chord = next
        cancel()
    }

    func cancel() {
        guard let pipe = pause else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pause = nil
        busy = true
        recording = false
        if !conflict { error = nil }
        status = "Resuming…"
        try? pipe.fileHandleForWriting.close()
    }
}
