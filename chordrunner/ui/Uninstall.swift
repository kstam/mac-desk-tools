import SwiftUI

private struct CanUninstall: FocusedValueKey {
    typealias Value = Bool
}

extension FocusedValues {
    var canUninstall: Bool? {
        get { self[CanUninstall.self] }
        set { self[CanUninstall.self] = newValue }
    }
}

struct UninstallCommands: Commands {
    @FocusedValue(\.canUninstall) private var allowed
    @StateObject private var uninstaller = Uninstaller()

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            if Bundle.main.bundleURL.path == Layout.installed.root {
                Button("Uninstall ChordRunner…") {
                    Task { await uninstaller.openInstaller() }
                }.disabled(allowed != true || uninstaller.opening)
            }
        }
    }
}

@MainActor
private final class Uninstaller: ObservableObject {
    @Published private(set) var opening = false

    func openInstaller() async {
        guard !opening else { return }
        opening = true
        defer { opening = false }

        let prompt = NSAlert()
        prompt.messageText = "Uninstall ChordRunner?"
        prompt.informativeText = """
        ChordRunner will quit and open the removal package. In macOS Installer, click “Install” to uninstall ChordRunner.

        This stops the shortcut and Hyper Key, removes the app and requests a reset of their keyboard permissions.

        Your saved settings and script will be kept. Unsaved edits will be lost.
        """
        prompt.addButton(withTitle: "Cancel")
        prompt.addButton(withTitle: "Open Installer")
        guard prompt.runModal() == .alertSecondButtonReturn else { return }

        // Opening Installer alone must never stop services or reset permissions.
        let (ok, reply) = await Control.run(["removal-package"])
        let package = RemovalPackage.installed.url
        do {
            guard ok && reply == package.path else {
                throw Failure(ok ? "Unexpected removal package location." : reply)
            }
            let installer = URL(fileURLWithPath: "/System/Library/CoreServices/Installer.app")
            _ = try await NSWorkspace.shared.open([package], withApplicationAt: installer,
                                                  configuration: NSWorkspace.OpenConfiguration())
            NSApp.terminate(nil)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Couldn’t open the uninstaller"
            alert.informativeText = String(describing: error)
            alert.runModal()
        }
    }
}
