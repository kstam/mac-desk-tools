import AppKit
import Carbon.HIToolbox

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
    @Published var access: String?
    @Published var accessError: String?
    @Published private(set) var checking = false
    @Published private(set) var requested = false
    @Published private var testing = false
    private var revision = 0
    var openInputSettings: () -> Bool = {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
    }
    private let run: ([String]) async -> (Bool, String)
    private let file: URL

    init(file: URL = Settings.file, run: @escaping ([String]) async -> (Bool, String) = { await Control.run($0) }) {
        self.file = file
        self.run = run
    }

    @Published var detail = ""
    private var original: Data?
    private var baseline = Settings(shortcut: "", script: "")
    private var monitor: Any?
    private var pause: FileHandle?
    private var draft: Settings { Settings(shortcut: chord, script: path) }
    var launchFailed: Bool { detail.hasPrefix(ListenerJobs.failurePrefix) }
    var canSave: Bool {
        !busy && !recording && !conflict && !chord.isEmpty && !path.isEmpty &&
            (draft != baseline || (!online && (!launchFailed || error?.hasPrefix("Allow ChordRunner in Login Items") == true)))
    }

    var inputDenied: Bool { detail.hasPrefix(KeyboardStatus.denied) }
    var checkingAccess: Bool { checking || (access == nil && accessError == nil) }
    var needsAccess: Bool {
        !busy && !recording && !online && (inputDenied || access != "granted")
    }
    var testMessage: String? {
        guard testing, online, draft == baseline else { return nil }
        switch detail {
        case "Listening": return "Press \(Recorder.display(chord)) on the USB keyboard to test it."
        case "Listening. Last script exit 0": return "Test passed. /usr/bin/true exited with code 0."
        default: return detail
        }
    }
    var testAvailable: Bool {
        !busy && !recording && !conflict && !launchFailed && !chord.isEmpty &&
        (original == nil || baseline.script == "/usr/bin/true") &&
        (path.isEmpty || path == "/usr/bin/true")
    }

    var title: String {
        if busy || recording || online || status == "Checking…" { return status }
        if inputDenied && access == "granted" { return "Keyboard access denied" }
        if needsAccess {
            if checkingAccess { return "Checking…" }
            return accessError == nil ? "Input Monitoring required" : "Check Input Monitoring"
        }
        if launchFailed { return "Launch failed" }
        if path.isEmpty { return "Choose a script" }
        if chord.isEmpty { return "Record a shortcut" }
        if KeyboardStatus.isFailure(detail) { return "Keyboard unavailable" }
        return draft != baseline ? "Ready to save" : "Save to start"
    }

    private func edited() {
        saved = false
        if !conflict { error = nil }
    }

    func load(force: Bool = false) {
        guard !busy && !recording else { return }
        let data = try? Data(contentsOf: file)
        guard force || data != original else { return }
        if !force && draft != baseline {
            conflict = true
            error = "Settings changed outside this window. Reload before saving."
            return
        }
        testing = false
        original = data
        conflict = false
        let value = data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        baseline = value ?? Settings(shortcut: "", script: "")
        chord = baseline.shortcut
        path = baseline.script
        if data != nil && value == nil { error = "Cannot read the saved settings. Choose both values again." }
    }

    func refresh(recheck: Bool = false) async {
        guard !busy && !recording else { return }
        let current = revision
        let (running, output) = await run(["status"])
        guard !busy && !recording && current == revision else { return }
        load()
        detail = output.components(separatedBy: "\n").first ?? ""
        online = running && detail.hasPrefix("Listening")
        if launchFailed { testing = false }
        status = online ? "Listening" : "Stopped"
        if online {
            accessError = nil
            if error?.hasPrefix(KeyboardStatus.denied) == true || error?.hasPrefix(ListenerJobs.failurePrefix) == true {
                error = nil
            }
        } else if recheck || (access == nil && accessError == nil) {
            await checkAccess()
        }
    }

    func checkAccess(request: Bool = false, retry: Bool = false) async {
        guard !checking && !busy && !recording && !online else { return }
        checking = true
        let previous = access
        let prompt = request && !requested
        if request { requested = true }
        defer { checking = false }
        let (ok, reply) = await run([prompt ? "request-input" : "check-input"])
        guard !busy && !recording && !online else { return }
        access = ok ? reply : nil
        accessError = ok ? nil : reply
        if request && access != "granted" && !openInputSettings() {
            accessError = "Open System Settings → Privacy & Security → Input Monitoring."
        }
        guard (retry || request || previous != "granted") && inputDenied && access == "granted" && !conflict else { return }
        // Recheck the saved listener only. Never submit edits from the window.
        busy = true
        revision += 1
        status = "Rechecking…"
        error = nil
        let (ready, result) = await run(["retry-input"])
        busy = false
        await refresh()
        if !ready { showFailure(result) }
    }

    private func showFailure(_ message: String) {
        error = (KeyboardStatus.isFailure(message) || launchFailed) && message == detail ? nil : message
    }

    func repair() async {
        guard launchFailed && !busy && !recording && !conflict else { return }
        busy = true
        revision += 1
        error = nil
        status = "Repairing…"
        let (ok, message) = await run(["repair"])
        busy = false
        await refresh(recheck: true)
        if !ok {
            if launchFailed && message.hasPrefix(ListenerJobs.failurePrefix) {
                error = "Repair did not restore the listener. Share the service name and launch error with your administrator."
            } else {
                showFailure(message)
            }
        }
    }

    func revealHelper() {
        let helper = URL(fileURLWithPath: Layout.installed.path(Layout.app))
        NSWorkspace.shared.activateFileViewerSelecting([helper])
    }

    func save(test: Bool = false) async {
        load()
        if test {
            guard testAvailable else { return }
            path = "/usr/bin/true"
        } else if !canSave { return }
        do { try draft.validate() } catch { self.error = String(describing: error); return }
        busy = true
        revision += 1
        error = nil
        detail = ""
        status = "Starting listener…"
        online = false
        testing = false
        let submitted = draft
        let (ok, message) = await run(["configure", submitted.shortcut, submitted.script])
        busy = false
        load(force: true)
        // A corrected script can be saved while launchd still needs repair.
        saved = ok || (message.hasPrefix(ListenerJobs.failurePrefix) && baseline == submitted)
        // Configure persists settings before attempting to open the keyboard.
        // Keep this test armed through a denial only if the saved pair matches.
        testing = baseline == submitted && submitted.script == "/usr/bin/true" &&
            (ok || message.hasPrefix(KeyboardStatus.denied))
        await refresh()
        if !ok { showFailure(message) }
        if inputDenied { await checkAccess() }
    }

    func record() {
        guard !busy && !recording else { return }
        NSApp.activate(ignoringOtherApps: true)
        do { pause = try RecordingLock.begin() }
        catch { self.error = String(describing: error); return }
        error = nil
        saved = false
        online = false
        recording = true
        status = "Paused"
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording else { return event }
            if !event.isARepeat { self.accept(Int(event.keyCode), event.modifierFlags) }
            return nil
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
        guard let lock = pause else { return }
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        pause = nil
        recording = false
        if !conflict { error = nil }
        status = "Resuming…"
        do { try RecordingLock.finish(lock) }
        catch { self.error = String(describing: error) }
        Task { await refresh() }
    }
}
