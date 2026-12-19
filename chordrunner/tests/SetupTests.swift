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

        var permission = "unknown"
        var listener = "Stopped. ChordRunner agent: missing"
        var opened = 0, requests = 0, retries = 0, saves = 0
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
        precondition(model.title == "Choose a script" && retries == 0 && saves == 0)

        model.chord = "ctrl+opt+cmd+k"
        precondition(model.testAvailable)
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
        print("Input Monitoring, listener recovery and shortcut test checks passed")
    }
}
