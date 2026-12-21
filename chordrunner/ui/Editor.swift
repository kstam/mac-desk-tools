import AppKit
import Carbon.HIToolbox

@MainActor
final class Editor: ObservableObject {
    @Published var chord = "" { didSet { edited() } }
    @Published var path = "" {
        didSet {
            if !path.utf8.elementsEqual(oldValue.utf8) {
                approvedFingerprint = nil
                review = nil
            }
            edited()
        }
    }
    struct Review: Identifiable {
        let id = UUID()
        let path: String
        let fingerprint: String
        let preview: String?
        let systemPath: String?
    }
    @Published var review: Review?
    @Published private(set) var reviewing = false
    @Published private(set) var approvedFingerprint: String?
    var allowsLocked: Bool { approvedFingerprint != nil }
    var approvalBlocked: Bool { detail.hasPrefix("Listening. Script approval required") }
    var ready: Bool { online && !approvalBlocked && !needsRestart }
    var needsReview: Bool {
        approvalBlocked && allowsLocked &&
            baseline.approvedFingerprint == approvedFingerprint
    }
    // A previous agent may still report Listening after a failed restart.
    @Published private var restartPending = false
    var needsRestart: Bool {
        draft == baseline && !launchFailed && !needsReview &&
            (restartPending || detail == ListenerReport.restart ||
             detail.hasPrefix("Listening. Script blocked.") || (approvalBlocked && !allowsLocked))
    }
    var listenerHelp: String {
        if detail == ListenerReport.restart { return detail }
        if needsReview { return "Script blocked. Click Review Script… or turn off locked access, then save." }
        if needsRestart { return "Check the script, then click Save to restart the listener." }
        if approvalBlocked { return "The saved script is blocked. Save your changes to update it." }
        return detail
    }
    @Published private var legacy = false
    var needsMigration: Bool { legacy && savedUnlockedOnly }
    var savedAccessOff: Bool { original != nil && !baseline.script.isEmpty && baseline.approvedFingerprint == nil }
    var savedUnlockedOnly: Bool { savedAccessOff && draft == baseline }
    var canReview: Bool { !path.isEmpty && !busy && !recording && !conflict && !reviewing && review == nil }

    func requestReview() async {
        guard canReview else { return }
        reviewing = true
        defer { reviewing = false }
        let script = path
        do {
            let snapshot = try await Task.detached {
                try ScriptTrust.review(script)
            }.value
            guard path.utf8.elementsEqual(script.utf8), !conflict else { return }
            review = Review(path: script, fingerprint: snapshot.fingerprint, preview: snapshot.preview,
                            systemPath: snapshot.systemPath)
        } catch {
            if !conflict && path.utf8.elementsEqual(script.utf8) { self.error = String(describing: error) }
        }
    }

    func approve(_ snapshot: Review) {
        guard review?.id == snapshot.id, !conflict else { return }
        review = nil
        approvedFingerprint = snapshot.fingerprint
        edited()
    }

    func disallowLocked() {
        approvedFingerprint = nil
        edited()
    }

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
    private var draft: Settings { Settings(shortcut: chord, script: path, approvedFingerprint: approvedFingerprint) }
    var launchFailed: Bool { detail.hasPrefix(ListenerJobs.failurePrefix) }
    var needsLoginApproval: Bool { error.map(Control.requiresLoginApproval) ?? false }
    var canSave: Bool {
        !busy && !recording && !conflict && !reviewing && review == nil && !chord.isEmpty && !path.isEmpty &&
            (draft != baseline || needsRestart || (!online && (!launchFailed || needsLoginApproval)))
    }

    var inputDenied: Bool { detail.hasPrefix(KeyboardStatus.denied) }
    var checkingAccess: Bool { checking || (access == nil && accessError == nil) }
    var needsAccess: Bool {
        !busy && !recording && !online && (inputDenied || access != "granted")
    }
    var canDisableSavedAccess: Bool {
        needsAccess && !checkingAccess && !conflict && !reviewing && review == nil && baseline.approvedFingerprint != nil
    }

    func disableSavedAccess() async {
        // Never apply a draft or revoke an externally replaced binding.
        guard canDisableSavedAccess else { return }
        let savedBinding = baseline
        load()
        guard canDisableSavedAccess, baseline == savedBinding else { return }
        await submit(Settings(shortcut: baseline.shortcut, script: baseline.script), revokeSaved: true)
    }

    var testMessage: String? {
        guard testing, online, !needsRestart, !approvalBlocked, draft == baseline else { return nil }
        switch detail {
        case "Listening":
            let mode = allowsLocked ? "unlocked or locked" : "while unlocked only"
            return "Press \(Recorder.display(chord)) on the USB keyboard to test it \(mode)."
        case "Listening. Last script exit 0": return "Test passed. /usr/bin/true exited with code 0."
        default: return detail
        }
    }
    var testAvailable: Bool {
        !busy && !recording && !conflict && !reviewing && review == nil && !launchFailed && !chord.isEmpty &&
        (original == nil || baseline.script == "/usr/bin/true") &&
        (path.isEmpty || path == "/usr/bin/true")
    }

    var title: String {
        if approvalBlocked { return "Script blocked" }
        if needsRestart && !busy && !recording && !needsAccess { return "Save to restart" }
        if busy || recording || online || status == "Checking…" { return status }
        if inputDenied && access == "granted" { return "Keyboard access denied" }
        if needsAccess {
            if checkingAccess { return "Checking…" }
            return accessError == nil ? "Input Monitoring required" : "Check Input Monitoring"
        }
        if needsLoginApproval { return "Allow background activity" }
        if launchFailed { return "Launch failed" }
        if chord.isEmpty { return "Record a shortcut" }
        if path.isEmpty { return "Choose a script" }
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
        review = nil
        if !force && draft != baseline {
            conflict = true
            error = "Settings changed outside this window. Reload before saving."
            return
        }
        testing = false
        if original != data { restartPending = false }
        original = data
        conflict = false
        let value = data.flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        let fields = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        legacy = value != nil && fields?["approvedFingerprint"] == nil
        baseline = value ?? Settings(shortcut: "", script: "")
        chord = baseline.shortcut
        path = baseline.script
        approvedFingerprint = baseline.approvedFingerprint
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
            if error?.hasPrefix(KeyboardStatus.denied) == true || error?.hasPrefix(ListenerJobs.failurePrefix) == true
                || (needsLoginApproval && draft == baseline) {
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
        if message.contains(Settings.review) && allowsLocked {
            error = needsReview ? nil : "Script changed. Click Review Script… or turn off locked access, then save."
            return
        }
        error = (KeyboardStatus.isFailure(message) || launchFailed) && message == detail ? nil : message
    }

    func repair() async {
        guard launchFailed && !busy && !recording && !conflict else { return }
        busy = true
        revision += 1
        error = nil
        status = "Repairing…"
        let (ok, message) = await run(["repair"])
        if ok { restartPending = false }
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

    func save(test: Bool = false, keepUnlocked: Bool = false) async {
        load()
        if keepUnlocked {
            guard needsMigration && canReview else { return }
        } else if test {
            guard testAvailable else { return }
            path = "/usr/bin/true"
        } else if !canSave { return }
        await submit(draft, keepUnlocked: keepUnlocked)
    }

    private func submit(_ submitted: Settings, keepUnlocked: Bool = false, revokeSaved: Bool = false) async {
        let revoking = submitted.approvedFingerprint == nil && baseline.approvedFingerprint != nil &&
            submitted.script.utf8.elementsEqual(baseline.script.utf8) && submitted.shortcut == baseline.shortcut
        if !revoking {
            do { try submitted.validateBinding() } catch { self.error = String(describing: error); return }
        }
        // The CLI validates the file and rechecks the reviewed bytes at save time.
        // Never recompute an approval from the path when saving a shortcut edit.
        busy = true
        revision += 1
        error = nil
        detail = ""
        status = "Starting listener…"
        online = false
        testing = false
        var args = ["configure", submitted.shortcut, submitted.script]
        if keepUnlocked || (original != nil && baseline.script.isEmpty) ||
            submitted.approvedFingerprint != baseline.approvedFingerprint ||
            (!submitted.script.utf8.elementsEqual(baseline.script.utf8) && submitted.approvedFingerprint != nil) {
            if let fingerprint = submitted.approvedFingerprint {
                args += ["--allow-locked", fingerprint]
            } else {
                args += ["--disallow-locked"]
            }
        }
        let (ok, message) = await run(args)
        busy = false
        if revokeSaved {
            // A denial can follow a successful write. Advance only the saved
            // baseline and never let a draft silently restore this approval.
            if let data = try? Data(contentsOf: file),
               (try? JSONDecoder().decode(Settings.self, from: data)) == submitted {
                original = data
                baseline = submitted
                if path.utf8.elementsEqual(submitted.script.utf8) { approvedFingerprint = nil }
            } else {
                load()
            }
        } else {
            // A rejected edit leaves the original file intact. Retain the draft.
            load(force: ok || (try? Data(contentsOf: file)) != original)
        }
        // A corrected script can be saved while launchd still needs repair.
        saved = draft == submitted && (ok || (message.hasPrefix(ListenerJobs.failurePrefix) && baseline == submitted))
        // Configure persists settings before attempting to open the keyboard.
        // Keep this test armed through a denial only if the saved pair matches.
        testing = baseline == submitted && submitted.script == "/usr/bin/true" &&
            (ok || message.hasPrefix(KeyboardStatus.denied))
        if baseline == submitted {
            restartPending = ok ? revoking && message.hasPrefix("Locked use disabled.") :
                !message.hasPrefix(KeyboardStatus.denied) && !message.hasPrefix(ListenerJobs.failurePrefix)
        }
        await refresh()
        if !ok && !conflict { showFailure(message) }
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
