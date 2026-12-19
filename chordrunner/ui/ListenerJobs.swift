import Foundation

// launchctl print is diagnostic output. Recognize only explicit top-level
// fields. A scheduled spawn, an idle on-demand helper or a previous exit
// alone is not evidence that registration needs repair.
struct ListenerJobs {
    enum Service { case agent, helper }
    struct PendingUpdate: Equatable {
        let service: Service
        let id: UUID
    }

    static let failurePrefix = "macOS could not launch "
    let agentLoaded: Bool
    let agentPID: Int32?
    let running: Bool
    let helperFailed: Bool
    let failure: String?
    let pendingUpdate: PendingUpdate?
    let retried: Bool

    init(agent: String?, helper: String?) {
        agentLoaded = agent != nil
        let login = Job(agent)
        let detector = Job(helper)
        agentPID = login.pid
        running = agentPID != nil && detector.pid != nil
        let helperFailure = detector.failure("the keyboard helper")
        helperFailed = helperFailure != nil
        let agentFailure = login.failure("the login agent")
        failure = agentFailure ?? helperFailure
        let failed = agentFailure != nil ? login : detector
        // launchd asks for a new lightweight code requirement on its NEXT
        // spawn. Re-registering before then can reuse the obsolete BTM item.
        if failure != nil, failed.needsUpdate,
           let id = UUID(uuidString: String(failed.field("BTM uuid") ?? "")) {
            pendingUpdate = PendingUpdate(service: agentFailure != nil ? .agent : .helper, id: id)
        } else {
            pendingUpdate = nil
        }
        retried = (Int(failed.field("runs") ?? "") ?? 0) >= 2
    }

    private struct Job {
        let lines: [Substring]
        init(_ text: String?) { lines = (text ?? "").split(separator: "\n") }

        func field(_ name: String) -> Substring? {
            let prefix = "\t\(name) = "
            return lines.first { $0.hasPrefix(prefix) }?.dropFirst(prefix.count)
        }

        var pid: Int32? {
            guard let value = Int32(field("pid") ?? ""), value > 0 else { return nil }
            return value
        }

        var needsUpdate: Bool {
            field("properties")?.split(separator: "|").contains {
                $0.trimmingCharacters(in: .whitespaces) == "needs LWCR update"
            } == true
        }

        func failure(_ name: String) -> String? {
            guard pid == nil, field("job state") == "spawn failed" else { return nil }
            let code = field("last exit code")?.prefix(while: { $0.isNumber })
            let reason = code.flatMap { Int32($0) }.map { " (launchd exit \($0))" } ?? ""
            return "\(ListenerJobs.failurePrefix)\(name)\(reason). Use Repair Listener to register both services again."
        }
    }
}

// The first line belongs to the agent. Keep it out of CLI and UI messages.
struct ListenerReport {
    let pid: Int32
    let text: String

    init?(_ file: URL) {
        guard let raw = try? String(contentsOf: file, encoding: .utf8),
              let split = raw.firstIndex(of: "\n"), let pid = Int32(raw[..<split]), pid > 0 else { return nil }
        self.pid = pid
        text = String(raw[raw.index(after: split)...])
    }
}
