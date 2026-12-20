import Foundation
import IOKit

@main
enum SetupTests {
    @MainActor
    static func main() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("config.json")
        let denial = KeyboardStatus.failure(kIOReturnNotPermitted)
        precondition(denial.contains("0xe00002e2") && denial.contains("administrator"))
        precondition(KeyboardStatus.failure(kIOReturnExclusiveAccess).contains("exclusive"))
        precondition(!KeyboardStatus.failure(kIOReturnError).contains("Input Monitoring"))

        precondition(Control.requiresLoginApproval("Allow ChordRunner in System Settings → General → Login Items & Extensions. Then click Continue."))
        precondition(!Control.requiresLoginApproval("The login agent timed out waiting for the keyboard helper. Check Login Items & Extensions."))

        var permission = "unknown"
        var listener = "Stopped. ChordRunner agent: missing"
        var opened = 0, requests = 0, retries = 0, saves = 0, repairs = 0
        var blocked = false
        var saveFailure: String?
        let model = Editor(file: file) { args in
            switch args[0] {
            case "status": return (listener.hasPrefix("Listening"), listener)
            case "check-input": return (true, permission)
            case "request-input":
                requests += 1
                permission = "denied"
                return (true, permission)
            case "retry-input":
                retries += 1
                listener = blocked ? denial : "Listening"
                return (!blocked, listener)
            case "repair":
                repairs += 1
                if blocked { return (false, listener) }
                listener = "Listening"
                return (true, listener)
            case "configure":
                precondition(args == ["configure", "ctrl+opt+cmd+k", "/usr/bin/true"])
                saves += 1
                try! Settings(shortcut: args[1], script: args[2]).save(file)
                listener = saveFailure ?? "Listening"
                return (saveFailure == nil, listener)
            default: fatalError("Unexpected command")
            }
        }
        model.openInputSettings = { opened += 1; return true }
        await model.refresh(recheck: true)
        precondition(model.title == "Input Monitoring required" && requests == 0)
        await model.checkAccess(request: true)
        await model.refresh(recheck: true)
        precondition(model.needsAccess && opened == 1 && requests == 1)
        await model.checkAccess(request: true)
        precondition(opened == 2 && requests == 1)
        permission = "granted"
        await model.refresh(recheck: true)
        precondition(model.title == "Record a shortcut" && !model.testAvailable && retries == 0 && saves == 0)

        model.chord = "ctrl+opt+cmd+k"
        precondition(model.title == "Choose a script" && model.testAvailable && !model.canSave)
        await model.save(test: true)
        precondition(model.title == "Listening" && model.testMessage!.contains("Press"))
        listener = "Listening. Last script exit 0"
        await model.refresh()
        precondition(model.testMessage!.contains("passed"))
        model.load(force: true)
        precondition(model.testMessage == nil)
        await model.save(test: true)
        precondition(model.testMessage!.contains("Press") && saves == 2)

        // A user-session grant alone does not prove device access.
        permission = "denied"
        listener = denial
        model.path = "/usr/bin/false"
        await model.refresh(recheck: true)
        precondition(model.needsAccess && !model.online && retries == 0)
        blocked = true
        permission = "granted"
        await model.refresh(recheck: true)
        await model.refresh(recheck: true)
        precondition(model.title == "Keyboard access denied" && retries == 1)
        blocked = false
        await model.checkAccess(retry: true)
        precondition(model.online && retries == 2 && saves == 2 && model.path == "/usr/bin/false")

        try Settings(shortcut: model.chord, script: "/usr/bin/false").save(file)
        model.load(force: true)
        model.path = ""
        await model.save(test: true)
        precondition(!model.testAvailable && saves == 2)
        // A status error may match the save failure exactly. Only keyboard
        // diagnostics have their own dedicated place in the window.
        try Settings(shortcut: model.chord, script: "/usr/bin/true").save(file)
        model.load(force: true)
        saveFailure = "Detector unavailable"
        await model.save(test: true)
        precondition(model.error == saveFailure && model.testMessage == nil)

        // Configuration was written before the device refused access. Resume
        // that test on approval, without configuring the shortcut twice.
        saveFailure = denial
        permission = "denied"
        await model.save(test: true)
        precondition(model.inputDenied && model.error == nil && model.testMessage == nil)
        permission = "granted"
        await model.refresh(recheck: true)
        precondition(model.online && model.testMessage?.contains("Press") == true && saves == 4)
        listener = "Listening. Last script exit 0"
        await model.refresh()
        precondition(model.testMessage?.contains("passed") == true)
        // A failed helper should not lead to another Save or silently
        // submit a draft when the user repairs the saved listener.
        let failed = ListenerJobs.failurePrefix + "the keyboard helper (launchd exit 78)."
        saveFailure = failed
        await model.save(test: true)
        precondition(model.launchFailed && !model.online)
        listener = "Listening. Last script exit 0"
        await model.refresh()
        precondition(model.online && model.testMessage == nil)
        listener = failed
        await model.refresh()
        precondition(model.title == "Launch failed" && !model.canSave && !model.testAvailable)
        await model.refresh(recheck: true)
        precondition(repairs == 0)
        model.path = "/usr/bin/false"
        blocked = true
        await model.repair()
        precondition(model.error?.contains("administrator") == true && !model.online)
        blocked = false
        await model.repair()
        precondition(model.online && model.error == nil && repairs == 2 && saves == 5)
        precondition(model.path == "/usr/bin/false" && model.canSave)
        // Repair reads the saved path, so a missing script must be correctable
        // even when launchd cannot start the helper.
        let removed = Settings(shortcut: model.chord, script: folder.appendingPathComponent("gone").path)
        try JSONEncoder().encode(removed).write(to: file)
        model.load(force: true)
        listener = failed
        await model.refresh()
        precondition(!model.canSave && model.launchFailed)
        model.path = "/usr/bin/true"
        precondition(model.canSave)
        await model.save()
        let corrected = try Settings.read(file)
        precondition(corrected.script == "/usr/bin/true" && model.saved && model.launchFailed)
        await model.repair()
        precondition(model.online && model.testMessage == nil && repairs == 3 && saves == 6)

        // If approval outlasts the automatic wait, the still-failed job
        // must not disable the Save action that resumes setup.
        saveFailure = "Allow ChordRunner in Login Items & Extensions, then click Save."
        await model.save(test: true)
        listener = failed
        await model.refresh()
        precondition(model.launchFailed && model.canSave && model.needsLoginApproval && model.error == saveFailure)
        precondition(model.title == "Allow background activity")
        saveFailure = nil
        await model.save()
        precondition(model.online && !model.needsLoginApproval && repairs == 3 && model.error == nil)
        // The approved listener can resume on its own before another Save.
        model.error = "Allow ChordRunner in Login Items & Extensions, then click Save."
        await model.refresh(recheck: true)
        precondition(model.online && !model.needsLoginApproval && model.error == nil)
        print("Input Monitoring, listener recovery and shortcut test checks passed")
    }
}
