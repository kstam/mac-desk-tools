import Foundation

// The first line belongs to the agent. Keep it out of CLI and UI messages.
struct ListenerReport {
    let pid: Int32
    let text: String

    init?(_ file: URL) {
        guard let raw = try? String(contentsOf: file, encoding: .utf8),
              let split = raw.firstIndex(of: "\n"), let pid = Int32(raw[..<split]), pid > 0 else { return nil }
        self.pid = pid
        text = String(raw[raw.index(after: split)...])
    }
}
