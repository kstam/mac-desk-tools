import Foundation
import ServiceManagement

// SMAppService resolves plists relative to the caller's main bundle. Run these
// commands in the settings executable, even when invoked by the source CLI.
@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        guard args.dropFirst().first == "--service" else {
            ChordRunnerApp.main()
            return
        }
        guard getuid() >= 501, geteuid() == getuid(), args.count == 4 else { exit(64) }
        let service: SMAppService
        switch args[2] {
        case "agent": service = .agent(plistName: "local.chordrunner.login-agent.plist")
        case "helper": service = .daemon(plistName: "local.chordrunner.helper.plist")
        default: exit(64)
        }
        do {
            switch args[3] {
            case "register":
                switch service.status {
                case .notRegistered, .notFound: try service.register()
                default: break
                }
            case "unregister":
                if service.status == .notRegistered || service.status == .notFound { return }
                try service.unregister()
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
            fputs("ChordRunner \(args[2]) \(args[3]) failed: \(error as NSError)\n", stderr)
            exit(1)
        }
    }
}
