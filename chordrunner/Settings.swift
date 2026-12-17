import Foundation

struct Settings: Codable, Equatable {
    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".config/chordrunner")
    static let file = folder.appendingPathComponent("config.json")

    let shortcut: String
    let script: String

    func validate() throws {
        guard Shortcut(shortcut) != nil else {
            throw Failure("Expected e.g. ctrl+opt+cmd+j (two or more modifiers, including ctrl or cmd, then a letter or digit)")
        }
        guard script.hasPrefix("/"), !script.utf8.contains(0),
              (try? URL(fileURLWithPath: script).resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isExecutableFile(atPath: script) else {
            throw Failure("Expected an absolute path to an executable script")
        }
    }

    static func read(_ url: URL) throws -> Self {
        let data = try Data(contentsOf: url)
        guard let object = try JSONSerialization.jsonObject(with: data) as? [String: String],
              object.count == 2 else { throw Failure("Expected only shortcut and script") }
        let value = try JSONDecoder().decode(Self.self, from: data)
        try value.validate()
        return value
    }

    func save(_ url: URL) throws {
        try validate()
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(self).write(to: url, options: .atomic)
    }
}
