import Foundation

private let dock = Connection(usbNames: ["USB Hub", "Dell Pro Dock WD25"], ac: true)
private let battery = Connection(usbNames: ["Dell Pro Dock WD25"], ac: false)
private let away = Connection(usbNames: ["Dell Pro Dock WD25TB", "DELL U4025QW"], ac: true)

private final class Fake: SleepControl {
    var owned = false
    var setting = false
    var events = [String]()
    var failAt: String?
    var ignoreWrite = false

    func record(_ event: String) throws {
        events.append(event)
        if event == failAt { throw SleepError.writeFailed }
    }
    func ownsOverride() throws -> Bool { owned }
    func claim() throws { try record("claim"); owned = true }
    func clear() throws { try record("clear"); owned = false }
    func disabled() throws -> Bool { try record("read"); return setting }
    func setDisabled(_ value: Bool) throws {
        precondition(owned)
        try record("set \(value)")
        if !ignoreWrite { setting = value }
        try record("ack")
    }
}

private func expectFailure(_ operation: () throws -> Void) {
    do { try operation(); fatalError("Expected a failure") } catch {}
}

private func check(_ fake: Fake, _ connection: Connection?, _ expected: Protection) throws {
    let actual = try reconcile(fake, connection: connection)
    precondition(actual == expected)
}

@main
struct Tests {
    static func main() throws {
        var samples: [Connection?] = [nil, dock, away, nil, nil]
        precondition(Connection.sample { samples.removeFirst() }?.eligible == true)
        precondition(Connection.sample { samples.removeFirst() }?.eligible == false)
        precondition(Connection.sample { samples.removeFirst() } == nil && samples.isEmpty)

        // A new process starts with only the marker and kernel setting.
        // USB discovery may finish after the first snapshot at boot.
        let restart = Fake()
        restart.owned = true
        restart.setting = true
        try check(restart, dock, .protected)
        precondition(restart.events == ["read"])
        try check(restart, nil, .idle)
        precondition(!restart.setting && !restart.owned)
        try check(restart, dock, .protected)
        precondition(restart.setting && restart.owned)

        let undockedBoot = Fake()
        undockedBoot.owned = true
        undockedBoot.setting = true
        try check(undockedBoot, away, .idle)
        precondition(!undockedBoot.setting && !undockedBoot.owned)

        let two = Connection(usbNames: [Connection.dockName, Connection.dockName], ac: true)
        for inactive: Connection? in [battery, away, nil, two] {
            let f = Fake()
            try check(f, inactive, .idle)
            precondition(f.events.isEmpty)
            try check(f, dock, .protected)
            precondition(f.events == ["read", "claim", "set true", "ack", "read"])
            f.events = []
            try check(f, Connection(usbNames: [Connection.dockName], ac: true), .protected)
            precondition(f.events == ["read"]) // KVM moved the USB peripherals
            try check(f, inactive, .idle)
            precondition(!f.setting && !f.owned)
            precondition(f.events.suffix(5) == ["read", "set false", "ack", "read", "clear"])
        }

        let external = Fake()
        external.setting = true
        try check(external, dock, .external)
        try check(external, nil, .idle)
        precondition(external.setting && !external.owned && external.events == ["read"])

        for failure in ["claim", "read", "set true", "ack"] {
            let f = Fake()
            f.failAt = failure
            expectFailure { _ = try reconcile(f, connection: dock) }
            f.failAt = nil
            try check(f, nil, .idle)
            precondition(!f.owned && !f.setting)
        }
        for failure in ["read", "set false", "ack", "clear"] {
            let f = Fake()
            try check(f, dock, .protected)
            f.failAt = failure
            expectFailure { _ = try reconcile(f, connection: away) }
            precondition(f.owned)
            f.failAt = nil
            try check(f, nil, .idle)
            precondition(!f.owned && !f.setting)
        }

        let f = Fake()
        f.ignoreWrite = true
        expectFailure { _ = try reconcile(f, connection: dock) }
        precondition(f.owned && !f.setting)
        f.ignoreWrite = false
        try check(f, dock, .protected)
        f.ignoreWrite = true
        expectFailure { _ = try reconcile(f, connection: nil) }
        precondition(f.owned && f.setting)
        f.ignoreWrite = false
        try check(f, nil, .idle)

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = Marker(path: directory.appendingPathComponent("test").path, owner: geteuid())
        try marker.create()
        let persisted = try Marker(path: marker.path, owner: geteuid()).exists()
        precondition(persisted)
        expectFailure { _ = try Marker(path: marker.path, owner: geteuid() + 1).exists() }
        expectFailure { try marker.create() }
        try marker.remove()
        try FileManager.default.createSymbolicLink(atPath: marker.path, withDestinationPath: "missing")
        expectFailure { _ = try marker.exists() }
        expectFailure { try marker.create() }
        expectFailure { try marker.remove() }
        let stub = directory.appendingPathComponent("power test")
        func stubCommand(_ body: String) throws {
            try ("#!/bin/sh\n" + body + "\n").write(to: stub, atomically: true, encoding: .utf8)
            precondition(chmod(stub.path, 0o700) == 0)
        }
        for value in [true, false] {
            try stubCommand("test \"$#\" = 3 && test \"$*\" = '-a disablesleep \(value ? 1 : 0)'")
            try SystemControl.runPMSet(value, executable: stub)
        }
        try stubCommand("exit 4")
        expectFailure { try SystemControl.runPMSet(true, executable: stub) }
        try stubCommand("exec /bin/sleep 10")
        expectFailure { try SystemControl.runPMSet(true, executable: stub, timeout: 0.1) }
        print("Passed WD25 Awake policy, recovery, ownership and command tests.")
    }
}
