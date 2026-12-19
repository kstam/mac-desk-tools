import Foundation
import Security

// Receive the passphrase and encrypted PKCS#12 together over a private pipe.
// Use the default Keychain access controls and leave trust settings alone.
let input = FileHandle.standardInput.readDataToEndOfFile()
guard let newline = input.firstIndex(of: 10),
      let password = String(data: input.prefix(upTo: newline), encoding: .utf8),
      !password.isEmpty else { exit(64) }
var options: [String: Any] = [kSecImportExportPassphrase as String: password]
switch Array(CommandLine.arguments.dropFirst()) {
case ["--install"]: break
#if compiler(>=6.0)
case ["--check"]:
    guard #available(macOS 15, *) else { exit(69) }
    options[kSecImportToMemoryOnly as String] = true
#endif
default: exit(64)
}
var items: CFArray?
let archive = input.dropFirst(newline + 1)
let status = SecPKCS12Import(archive as CFData, options as CFDictionary, &items)
guard status == errSecSuccess, let result = items as? [[String: Any]],
      result.count == 1, result[0][kSecImportItemIdentity as String] != nil else {
    fputs("Cannot import ChordRunner signing identity (OSStatus \(status)).\n", stderr)
    exit(1)
}
