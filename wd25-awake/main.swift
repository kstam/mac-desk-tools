import Foundation

let control = SystemControl()
func fail(_ message: String) -> Never {
    fputs("WD25 Awake: \(message)\n", stderr)
    exit(1)
}

do {
    let args = Array(CommandLine.arguments.dropFirst())
    if args == ["status"] {
        guard let current = connection() else { fail("Cannot read dock or power status") }
        print("WD25 count: \(current.docks)   AC: \(current.ac)   SleepDisabled: \(try control.disabled())   Owned: \(try control.ownsOverride())")
        exit(0)
    }
    guard args == ["run"] || args == ["restore"] else { fail("Expected status, run or restore") }
    guard geteuid() == 0 else { fail("Only the installed service and Installer can manage sleep") }
    // Serialize Installer cleanup with a terminating launchd job.
    let lock = open("/private/var/run/local.wd25.awake.lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
    guard lock >= 0 else { fail("Cannot open service lock") }
    // bootout can return before launchd has finished delivering SIGTERM.
    var attempts = args == ["restore"] ? 100 : 0
    while flock(lock, LOCK_EX | LOCK_NB) != 0 {
        guard errno == EWOULDBLOCK, attempts > 0 else { throw SleepError.alreadyRunning }
        attempts -= 1
        usleep(100_000)
    }
    if args == ["restore"] {
        _ = try reconcile(control, connection: nil)
        exit(0)
    }

    signal(SIGTERM, SIG_IGN)
    let stop = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    stop.setEventHandler {
        do {
            _ = try reconcile(control, connection: nil)
            exit(0)
        } catch { fail("Could not restore sleep: \(error)") }
    }
    stop.resume()
    let monitor = Monitor()
    monitor.start()
    withExtendedLifetime((monitor, stop)) { CFRunLoopRun() }
} catch { fail(String(describing: error)) }
