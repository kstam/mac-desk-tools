import Foundation

struct Settings: Codable, Equatable {
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/chordrunner")
    static let file = folder.appendingPathComponent("config.json")
    static let usage = "configure SHORTCUT SCRIPT [--allow-locked [FINGERPRINT] | --disallow-locked]"
    static let review = "Script approval required. Review the script, then approve it again with --allow-locked or save with --disallow-locked for unlocked use only."

    let shortcut: String
    let script: String
    // Absence (including old two-field files) means unlocked use only.
    let approvedFingerprint: String?

    init(shortcut: String, script: String, approvedFingerprint: String? = nil) {
        self.shortcut = shortcut
        self.script = script
        self.approvedFingerprint = approvedFingerprint
    }

    private static func isFingerprint(_ value: String) -> Bool {
        value.utf8.count == 64 && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    init(from decoder: Decoder) throws {
        let fields = try [String: String?](from: decoder)
        let fingerprint = fields["approvedFingerprint"] ?? nil
        guard let shortcut = fields["shortcut"] ?? nil, let script = fields["script"] ?? nil,
              Set(fields.keys).isSubset(of: ["shortcut", "script", "approvedFingerprint"]),
              fingerprint.map(Self.isFingerprint) ?? true else {
            throw Failure("Expected shortcut, script and an optional approval fingerprint.")
        }
        self.init(shortcut: shortcut, script: script, approvedFingerprint: fingerprint)
    }

    func encode(to encoder: Encoder) throws {
        // Explicit off is distinct from a legacy two-field file in the UI.
        let fields: [String: String?] = ["shortcut": shortcut, "script": script,
                                         "approvedFingerprint": approvedFingerprint]
        try fields.encode(to: encoder)
    }

    func validateBinding() throws {
        guard Shortcut(shortcut) != nil else {
            throw Failure("Expected e.g. ctrl+opt+cmd+j (two or more modifiers, including ctrl or cmd, then a letter or digit)")
        }
        try ScriptTrust.validate(script)
    }

    func validate() throws {
        try validateBinding()
        if let approvedFingerprint, try ScriptTrust.fingerprint(script) != approvedFingerprint {
            throw Failure(Self.review)
        }
    }

    static func read(_ url: URL) throws -> Self {
        let value = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
        // A changed script still has a binding. Keep the listener and editor
        // available for recovery. The runner must verify the pin at launch.
        try value.validateBinding()
        return value
    }

    enum Permission {
        case preserve, disallow, allow(String)

        init(_ options: [String], script: String) throws {
            switch options {
            case []: self = .preserve
            case ["--disallow-locked"]: self = .disallow
            case ["--allow-locked"]: self = .allow(try ScriptTrust.fingerprint(script))
            default:
                let prefix = "--allow-locked="
                let value: String
                if options.count == 2, options[0] == "--allow-locked" {
                    value = options[1]
                } else if options.count == 1, options[0].hasPrefix(prefix) {
                    value = String(options[0].dropFirst(prefix.count))
                } else { throw Failure("Expected \(Settings.usage)") }
                guard Settings.isFingerprint(value) else { throw Failure("Expected \(Settings.usage)") }
                self = .allow(value)
            }
        }
    }

    static func configure(_ shortcut: String, _ script: String, _ permission: Permission, at url: URL) throws {
        let approved: String?
        switch permission {
        case .preserve:
            // Never recompute an old approval when changing just the shortcut.
            // Decode without validating the old path so a missing file can be replaced.
            do {
                let saved = try JSONDecoder().decode(Self.self, from: Data(contentsOf: url))
                approved = saved.script.utf8.elementsEqual(script.utf8) ? saved.approvedFingerprint : nil
            } catch CocoaError.fileReadNoSuchFile { approved = nil }
            catch { throw Failure("Cannot read prior settings. Review the script and choose --allow-locked or --disallow-locked.") }
        case .disallow: approved = nil
        case .allow(let fingerprint): approved = fingerprint
        }
        try Self(shortcut: shortcut, script: script, approvedFingerprint: approved).save(url)
    }

    func revokesApproval(at url: URL) -> Bool {
        guard approvedFingerprint == nil,
              let saved = try? JSONDecoder().decode(Self.self, from: Data(contentsOf: url)) else { return false }
        return saved.approvedFingerprint != nil && saved.shortcut == shortcut && saved.script.utf8.elementsEqual(script.utf8)
    }

    func save(_ url: URL) throws {
        // Revocation must persist even if the executable is missing or unsafe.
        if !revokesApproval(at: url) { try validate() }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
