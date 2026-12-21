import CryptoKit
import Foundation

// The first line belongs to the agent. Keep it out of CLI and UI messages.
struct ListenerReport {
    static let restart = "Listener out of date. Locked access is unverified. Open ChordRunner and click Save to restart."
    let pid: Int32
    let text: String
    let binding: String?

    // Correlate status with the launch definition and the settings loaded
    // at startup. This is diagnostic metadata, never authorization.
    static func identity(_ settings: Settings, build: String) throws -> String {
        let data = try JSONEncoder().encode([build, settings.shortcut, settings.script, settings.approvedFingerprint])
        return Data(SHA256.hash(data: data)).base64EncodedString()
    }

    init?(_ file: URL) {
        guard let raw = try? String(contentsOf: file, encoding: .utf8),
              let split = raw.firstIndex(of: "\n") else { return nil }
        let header = raw[..<split].split(separator: " ", maxSplits: 1)
        guard let first = header.first, let pid = Int32(first), pid > 0 else { return nil }
        self.pid = pid
        // Hyper Key, startup errors and legacy agents have PID-only headers.
        binding = header.count == 2 ? String(header[1]) : nil
        text = String(raw[raw.index(after: split)...])
    }
}
