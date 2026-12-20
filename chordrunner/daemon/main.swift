import Foundation
import IOKit.hidsystem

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

    func selectHyper(_ usage: UInt32, reply: @escaping () -> Void) {
        guard let peer = NSXPCConnection.current() else { return }
        DispatchQueue.main.async {
            guard self.active === peer else { return }
            self.keyboard?.selectHyper(usage)
            reply()
        }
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
            let keyboard = Keyboard(shortcut, owner: self.owner) { [weak peer] match, timestamp in
                guard let runner = peer?.remoteObjectProxy as? Receiver else { return }
                switch match {
                case .physical: runner.trigger(at: timestamp)
                case .hyper: runner.triggerHyper(at: timestamp)
                }
            }
            self.keyboard = keyboard
            let result = keyboard.start()
            if result != 0 { keyboard.stop(); self.keyboard = nil }
            reply(result)
        }
    }
}

if geteuid() != 0 {
    // Launch Services starts a separate copy of this exact bundle as the
    // login user. Only the explicit request action may cause a system prompt.
    let args = Array(CommandLine.arguments.dropFirst())
    guard args == ["--check-input"] || args == ["--request-input"] else { exit(64) }
    let listen = kIOHIDRequestTypeListenEvent
    if args == ["--request-input"], IOHIDCheckAccess(listen) != kIOHIDAccessTypeGranted {
        _ = IOHIDRequestAccess(listen)
    }
    switch IOHIDCheckAccess(listen) {
    case kIOHIDAccessTypeGranted: print("granted")
    case kIOHIDAccessTypeDenied: print("denied")
    default: print("unknown")
    }
    exit(0)
}
guard CommandLine.arguments.count == 1, let uid = Owner.read() else { exit(1) }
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
