import Foundation
import CoreGraphics

// The daemon never reads user files or launches commands.
final class Listener: NSObject, NSXPCListenerDelegate, Detector {
    let owner: uid_t
    var active: NSXPCConnection?
    var keyboard: Keyboard?

    init(owner: uid_t) { self.owner = owner }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection peer: NSXPCConnection) -> Bool {
        guard peer.effectiveUserIdentifier == owner else { return false }
        peer.exportedInterface = NSXPCInterface(with: Detector.self)
        peer.exportedObject = self
        peer.remoteObjectInterface = NSXPCInterface(with: Receiver.self)
        peer.invalidationHandler = { [weak self, weak peer] in
            DispatchQueue.main.async {
                guard let self, let peer, self.active === peer else { return }
                self.keyboard?.stop()
                self.keyboard = nil
                self.active = nil
            }
        }
        peer.resume()
        return true
    }

    func listen(_ text: String, reply: @escaping (Int32) -> Void) {
        guard let peer = NSXPCConnection.current(), let shortcut = Shortcut(text) else {
            reply(-1)
            return
        }
        DispatchQueue.main.async { [peer] in
            self.keyboard?.stop()
            if self.active !== peer { self.active?.invalidate() }
            self.active = peer
            let keyboard = Keyboard(shortcut, owner: self.owner) { [weak peer] timestamp in
                (peer?.remoteObjectProxy as? Receiver)?.trigger(at: timestamp)
            }
            self.keyboard = keyboard
            let result = keyboard.start()
            if result != 0 { keyboard.stop(); self.keyboard = nil }
            reply(result)
        }
    }
}

if geteuid() != 0 {
    // Only the app bundle requests Input Monitoring. The script runner is separate.
    if !CGPreflightListenEventAccess() { _ = CGRequestListenEventAccess() }
    exit(CGPreflightListenEventAccess() ? 0 : 1)
}
let args = CommandLine.arguments
guard args.count == 2, let uid = uid_t(args[1]), uid >= 501 else { exit(1) }
let agent = Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("ChordRunnerAgent")
let delegate = Listener(owner: uid)
let listener = NSXPCListener(machServiceName: service)
listener.setConnectionCodeSigningRequirement(try requirement(for: agent))
listener.delegate = delegate
listener.resume()
// Keep the HID run loop alive even before the first XPC registration.
let port = NSMachPort()
RunLoop.main.add(port, forMode: .default)
RunLoop.main.run()
