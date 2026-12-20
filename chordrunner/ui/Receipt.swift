import CryptoKit
import Foundation
import Security

// Installer publishes the approved signing requirements and build outside the app.
struct Receipt: Equatable {
    static let path = "/private/var/db/local.chordrunner.receipt"
    let build: Int
    let signer: String
    let payload: String

    var text: String { "\(build) \(signer) \(payload)\n" }

    static func read() throws -> Receipt? {
        guard Layout(root: path).exists else { return nil }
        guard let raw = Owner.protectedText(path), let result = parse(raw) else {
            throw Failure("Invalid ChordRunner installation receipt. Check the installation before continuing.")
        }
        return result
    }

    static func parse(_ raw: String) -> Receipt? {
        let parts = raw.dropLast().split(separator: " ")
        guard parts.count == 3, let number = Int(parts[0]), number > 0,
              parts.dropFirst().allSatisfy({ $0.count == 64 && $0.allSatisfy(\.isHexDigit) }) else { return nil }
        let value = Receipt(build: number, signer: String(parts[1]), payload: String(parts[2]))
        return value.text == raw ? value : nil
    }

    static func forBundle(_ app: Layout) throws -> Receipt {
        guard let value = try app.plist("Contents/Info.plist")["CFBundleVersion"] as? String,
              let build = Int(value), build > 0 else { throw Failure("Invalid ChordRunner build number.") }
        var identities = SHA256()
        var content = SHA256()
        for name in [Layout.control, Layout.runner, Layout.detector] {
            var result: SecStaticCode?
            var requirement: SecRequirement?
            var data: CFData?
            let url = URL(fileURLWithPath: app.path(name))
            guard SecStaticCodeCreateWithPath(url as CFURL, [], &result) == errSecSuccess, let code = result,
                  SecCodeCopyDesignatedRequirement(code, [], &requirement) == errSecSuccess, let requirement,
                  SecStaticCodeCheckValidity(code, [], requirement) == errSecSuccess,
                  SecRequirementCopyData(requirement, [], &data) == errSecSuccess, let data else {
                throw Failure("Cannot verify the signing identity of \(name).")
            }
            identities.update(data: Data(SHA256.hash(data: data as Data)))
            content.update(data: Data(SHA256.hash(data: try Data(contentsOf: url))))
        }
        // Preserve the three-executable upgrade identity. The signed outer
        // bundle seals the new agent. Pin its exact bytes in the payload too.
        if build >= 19 {
            let url = URL(fileURLWithPath: app.path(Layout.hyperBinary))
            content.update(data: Data(SHA256.hash(data: try Data(contentsOf: url))))
        }
        return Receipt(build: build, signer: identities.finalize().map { String(format: "%02x", $0) }.joined(),
                       payload: content.finalize().map { String(format: "%02x", $0) }.joined())
    }

    func checkUpgrade(from old: Receipt) throws {
        guard build >= old.build else { throw Failure("This package is older than the installed app.") }
        if signer != old.signer {
            let steps = old.build < 15
                ? "Locate the original removal package first and follow the legacy removal instructions in README.md."
                : "Choose ChordRunner → Uninstall ChordRunner… in the installed app before reinstalling."
            throw Failure("The ChordRunner signing identity changed. Rebuild with the original identity or migrate once. " + steps + " Removal keeps the shortcut and script.")
        }
        guard self == old || build > old.build else {
            throw Failure("This build has different contents under the same version. Increase the build number.")
        }
    }
}
