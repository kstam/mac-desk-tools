import SwiftUI

// Match the running agent's report. The saved toggle alone cannot tell us
// which grants macOS has already issued or whether the tap is active.
struct HyperGuide {
    let permission: HyperPermission
    let pane: String
    let usesOverride: Bool
    let settingsURL: URL

    init?(status: String, version: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion) {
        guard let permission = HyperPermission.allCases.first(where: { $0.waiting == status }) else { return nil }
        self.permission = permission
        let input = permission == .input
        let modern = (version.majorVersion, version.minorVersion) >= (27, 3)
        usesOverride = !input && modern
        if input {
            pane = "Input Monitoring"
        } else if modern {
            pane = "System & App Protection Override"
        } else {
            pane = version.majorVersion >= 27 ? "Device Control and Data Access" : "Accessibility"
        }
        let anchor = input ? "ListenEvent" : "Accessibility"
        settingsURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(anchor)")!
    }
}

struct HyperPermissionCard: View {
    let guide: HyperGuide
    let agent: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text(guide.permission == .input ? "Detect Caps Lock presses" : "Allow keyboard control")
                .font(.headline).accessibilityAddTraits(.isHeader)
            Divider()
            HStack {
                PermissionStep(1, Text("In Privacy & Security, open **\(guide.pane)**."))
                Spacer(minLength: 8)
                Button("Open Settings…") { NSWorkspace.shared.open(guide.settingsURL) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityLabel("Open \(guide.pane) settings")
            }
            if guide.usesOverride {
                PermissionStep(2, Text("Click **+** and select **ChordRunnerHyperKey** under **Recently Requested**. If it’s missing, wait a few seconds and reopen **+**."))
                PermissionStep(3, Text("Review the access options. **Choose Apps** limits control to the apps you select. Hyper Key stays off if macOS blocks system-wide shortcuts."))
                PermissionNote("Overriding system protections gives the agent control of your entire Mac and access to all your data. You can leave Hyper Key off and keep using Script Shortcut.")
            } else {
                PermissionStep(2, Text("Turn on **ChordRunnerHyperKey** and confirm if macOS asks."))
                if guide.permission == .input {
                    PermissionNote("Input Monitoring lets the agent read keyboard input. It uses Caps Lock presses and releases to tell a tap from a hold.")
                } else {
                    PermissionNote("This lets the agent control your Mac so it can change keyboard shortcuts across apps.")
                }
            }
            Divider()
            MissingAppHelp(app: agent)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }
}
