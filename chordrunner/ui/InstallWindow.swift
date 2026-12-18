import SwiftUI
import ServiceManagement

@MainActor
private final class LaunchModel: ObservableObject {
    enum Phase { case checking, install, updating, attention, ready }
    @Published var phase = Phase.checking
    @Published var message = ""

    func prepare(_ action: String = "launch") async {
        phase = .checking
        var (ok, result) = await Control.run([action])
        if ok && result == "update" {
            phase = .updating
            (ok, result) = await Control.run(["setup"])
        }
        // The setup process ran from the Finder copy that it just replaced.
        // Let it exit, then use the new root-owned executable for registration.
        if ok && (result == "activate" || result == "resume") {
            (ok, result) = await Control.run([result])
        }
        switch (ok, result) {
        case (true, "ready"): phase = .ready
        case (true, "install"): phase = .install
        case (true, "permissions"):
            message = "Allow ChordRunner in General → Login Items & Extensions, then click Continue."
            phase = .attention
        default:
            message = result
            phase = .attention
        }
    }
}

struct LaunchWindow: View {
    @StateObject private var model = LaunchModel()
    @Environment(\.dismiss) private var dismiss
    private let installed = Bundle.main.bundleURL.path == Layout.installed.root

    var body: some View {
        if model.phase == .ready {
            SettingsWindow()
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    Text(installed ? "Set up ChordRunner" : "Move ChordRunner to Applications")
                        .font(.title2.weight(.semibold))
                }
                if !installed {
                    Text("Drag ChordRunner onto Applications in the disk image. For an update, choose Replace. Then open ChordRunner from Applications.")
                    HStack {
                        Spacer()
                        Button("Show Applications") {
                            NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications"))
                            dismiss()
                        }.keyboardShortcut(.defaultAction)
                    }
                } else {
                    switch model.phase {
                    case .checking, .updating:
                        HStack {
                            ProgressView().controlSize(.small)
                            Text(model.phase == .updating ? "Refreshing the keyboard helper…" : "Checking setup…")
                        }
                    case .install, .attention:
                        if model.phase == .install {
                            Text("The keyboard helper runs as root. Approve setup for this login account, then allow background activity and Input Monitoring for ChordRunnerHelper.")
                            Text("Your shortcut runs the script as you, even while this Mac is locked.")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(model.message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            if model.message.contains("Login Items") {
                                Button("Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                            }
                            Spacer()
                            Button("Quit") { dismiss() }.keyboardShortcut(.cancelAction)
                            Button("Continue") { Task { await model.prepare("setup") } }
                                .keyboardShortcut(.defaultAction)
                        }
                    case .ready: EmptyView()
                    }
                }
            }
            .padding(22).frame(width: 460)
            .task { if installed { await model.prepare() } }
        }
    }
}
