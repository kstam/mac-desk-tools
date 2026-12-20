import Foundation
import ServiceManagement

// SMAppService resolves plists relative to the caller's main bundle. Run these
// commands in the settings executable, even when invoked by the source CLI.
@main
enum Main {
    @MainActor static func main() async {
        let args = CommandLine.arguments
        if args.dropFirst().first == "--cli" {
            do { print(try Management().handle(Array(args.dropFirst(2)))) }
            catch { fputs("\(error)\n", stderr); exit(1) }
            return
        }
        guard args.dropFirst().first == "--service" else {
            ChordRunnerApp.main()
            return
        }
        guard getuid() >= 501, geteuid() == getuid(), args.count == 4 else { exit(64) }
        let service: SMAppService
        switch args[2] {
        case "hyper": service = .agent(plistName: "\(Layout.hyper).plist")
        case "agent": service = .agent(plistName: "local.chordrunner.login-agent.plist")
        case "helper": service = .daemon(plistName: "local.chordrunner.helper.plist")
        default: exit(64)
        }
        guard Bundle.main.bundleURL.path == Layout.installed.root, Owner.read() == getuid() else {
            fputs("ChordRunner requires the installed owner account.\n", stderr)
            exit(1)
        }
        do {
            switch args[3] {
            case "register":
                // The service CLI is also directly callable outside setup.
                try Layout.installed.verifyApproved(Command(), owner: getuid())
                switch service.status {
                case .notRegistered, .notFound: try service.register()
                default: break
                }
            case "unregister":
                if service.status == .notRegistered || service.status == .notFound { return }
                // Synchronous unregister can return before launchd has reaped
                // the job. Await the ServiceManagement completion before reuse.
                try await service.unregister()
                return
            case "status": break
            default: exit(64)
            }
            switch service.status {
            case .enabled: print("enabled")
            case .requiresApproval: print("approval")
            case .notRegistered: print("unregistered")
            case .notFound: print("missing")
            @unknown default: throw Failure("Unknown service state")
            }
        } catch {
            if args[3] == "register" && service.status == .requiresApproval {
                print("approval")
                return
            }
            let failure = error as NSError
            if args[3] == "register", args[2] == "helper",
               failure.domain == "SMAppServiceErrorDomain", failure.code == Int(EPERM),
               service.status == .notRegistered {
                print("settling")
                return
            }
            fputs("ChordRunner \(args[2]) \(args[3]) failed: \(error as NSError)\n", stderr)
            exit(1)
        }
    }
}
