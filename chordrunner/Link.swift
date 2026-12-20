import Foundation
import Security

let service = "local.chordrunner.helper"
@objc protocol Detector {
    func selectHyper(_ usage: UInt32, reply: @escaping () -> Void)
    func listen(_ shortcut: String, reply: @escaping (Int32) -> Void)
}
@objc protocol Receiver {
    func trigger(at timestamp: UInt64)
    func triggerHyper(at timestamp: UInt64)
}

// Restrict each end of the connection to the exact locally signed peer.
func requirement(for executable: URL) throws -> String {
    var code: SecStaticCode?
    var info: CFDictionary?
    guard SecStaticCodeCreateWithPath(executable as CFURL, [], &code) == errSecSuccess,
          let code, SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
          let digest = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
          digest.count == 20 else { throw Failure("Cannot verify the peer signature") }
    return "cdhash H\"" + digest.map { String(format: "%02x", $0) }.joined() + "\""
}
