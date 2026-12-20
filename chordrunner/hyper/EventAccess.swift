import AppKit
import CoreGraphics
import IOKit.hidsystem

// A request returning successfully does not establish access.
struct EventAccess {
    var check: (IOHIDRequestType) -> IOHIDAccessType = IOHIDCheckAccess
    var askPost: () -> Bool = CGRequestPostEventAccess
    var askInput: (IOHIDRequestType) -> Bool = IOHIDRequestAccess

    func granted(_ permission: HyperPermission, request: Bool = false) -> Bool {
        let type = permission == .postEvent ? kIOHIDRequestTypePostEvent : kIOHIDRequestTypeListenEvent
        if check(type) == kIOHIDAccessTypeGranted { return true }
        guard request else { return false }
        switch permission {
        case .postEvent: _ = askPost()
        case .input: _ = askInput(type)
        }
        return false  // The next check runs with a fresh process cache.
    }
}

// On macOS 27.3 both Quartz and IOHID can reuse a negative PostEvent
// decision for the life of the process. Keep setup queries out of the
// remapper until approval. The child runs this same signed executable
// under the agent's responsibility, never installs a tap or writes status.
struct SetupProbe {
    let executable: URL
    private static let allowed: Int32 = 20
    private static let pending: Int32 = 21

    static func run(_ args: [String], access: EventAccess = EventAccess()) -> Int32 {
        guard args.count == 2, ["--check", "--request"].contains(args[0]),
              let permission = HyperPermission(rawValue: args[1]) else { return 64 }
        return access.granted(permission, request: args[0] == "--request") ? allowed : pending
    }

    func check(_ permission: HyperPermission, request: Bool) throws -> Bool {
        let child = Process()
        child.executableURL = executable
        child.arguments = [request ? "--request" : "--check", permission.rawValue]
        try child.run()
        child.waitUntilExit()
        if child.terminationReason == .exit {
            switch child.terminationStatus {
            case Self.allowed: return true
            case Self.pending: return false
            default: break
            }
        }
        throw Failure("Could not check \(permission.title). Retry Hyper Key.")
    }
}

// Observe the return from Settings instead of launching a child every few
// seconds for as long as a permission is missing. No keyboard tap exists yet.
final class HyperSetup {
    private var access: HyperAccess
    private let probe: SetupProbe
    private let center: NotificationCenter
    private let interactive: Bool
    private let report: (String) -> Void
    private let activate: () throws -> Void
    private var observers: [NSObjectProtocol] = []
    private var waiting: HyperPermission?
    private var checking = false
    private var recheck = false
    private var scheduled: DispatchWorkItem?

    init(settings: HyperSettings, interactive: Bool, executable: URL,
         center: NotificationCenter, report: @escaping (String) -> Void,
         activate: @escaping () throws -> Void) {
        access = HyperAccess(settings, interactive: interactive)
        probe = SetupProbe(executable: executable)
        self.center = center
        self.interactive = interactive
        self.report = report
        self.activate = activate
    }

    func start() {
        for name in [NSWorkspace.didActivateApplicationNotification,
                     NSWorkspace.didDeactivateApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                self?.workspaceChanged(name, bundleID: app?.bundleIdentifier)
            })
        }
        check()
    }

    func workspaceChanged(_ name: Notification.Name, bundleID: String?) {
        let returned = name == NSWorkspace.didActivateApplicationNotification
            && bundleID == "local.chordrunner.settings"
        let leftSettings = (name == NSWorkspace.didDeactivateApplicationNotification
            || name == NSWorkspace.didTerminateApplicationNotification)
            && bundleID == "com.apple.systempreferences"
        if returned || leftSettings { schedule(after: 0.35) }
    }

    private func schedule(after delay: TimeInterval) {
        guard !observers.isEmpty else { return }
        scheduled?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.check() }
        scheduled = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func check() {
        guard !observers.isEmpty else { return }
        guard !checking else { recheck = true; return }
        checking = true
        // A permission dialog can delay the child. Keep the main run loop free
        // to receive workspace changes and serialize the one-shot requests.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try self.access.waiting(check: self.probe.check) }
            DispatchQueue.main.async { self.finish(result) }
        }
    }

    private func finish(_ result: Result<HyperPermission?, Error>) {
        checking = false
        if case .success(let pending?) = result {
            if pending != waiting {
                waiting = pending
                report(pending.waiting)
                // A system alert can finish without a Settings window.
                if interactive { schedule(after: 2) }
            }
            if recheck { schedule(after: 0.35); recheck = false }
            return
        }
        scheduled?.cancel()
        observers.forEach(center.removeObserver)
        observers.removeAll()
        do {
            _ = try result.get()
            try activate()
        } catch { report(String(describing: error)) }
    }
}
