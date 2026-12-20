import SwiftUI
import ServiceManagement

@MainActor
private final class LaunchModel: ObservableObject {
    enum Phase { case checking, install, updating, approval, attention, ready }
    @Published var phase = Phase.checking
    @Published var message = ""

    var checkLoginItemsOnReturn: Bool {
        phase == .approval || (phase == .attention && message.contains("Login Items"))
    }

    func prepare(_ action: String = "launch") async {
        phase = .checking
        var (ok, result) = await Control.run([action])
        if ok && result == "update" {
            phase = .updating
            (ok, result) = await Control.run(["setup"])
        }
        switch (ok, result) {
        case (true, "ready"): phase = .ready
        case (false, _) where KeyboardStatus.isFailure(result) || result.hasPrefix(ListenerJobs.failurePrefix):
            phase = .ready
        case (true, "install"): phase = .install
        case (true, "permissions"): phase = .approval
        case (false, _) where Control.requiresLoginApproval(result):
            phase = .approval
        default:
            message = String(result.prefix(600))
            phase = .attention
        }
    }
}

struct LaunchWindow: View {
    @StateObject private var model = LaunchModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    private let installed = Bundle.main.bundleURL.path == Layout.installed.root

    @StateObject private var editor = Editor()
    @State private var showHyper = false
    @State private var savingHyper = false
    @State private var hyperUpgrade: String?

    var body: some View {
        VStack(spacing: 0) {
            if installed {
                Picker("Feature", selection: $showHyper) {
                    Text("Script Shortcut").tag(false)
                    Text("Hyper Key").tag(true)
                }
                .labelsHidden().pickerStyle(.segmented).frame(width: 320).padding(.top, 16)
                .disabled(editor.busy || editor.recording || savingHyper || model.phase == .updating)
            }
            if showHyper {
                HyperPanel(upgrade: $hyperUpgrade, busy: $savingHyper)
            } else {
                scriptSetup
            }
        }
        .task {
            guard installed else { return }
            if (try? HyperSettings.read(Settings.folder.appendingPathComponent("hyper.json")))?.enabled == true {
                savingHyper = true
                let (ok, reply) = await Control.run(["hyper-key", "upgrade"])
                savingHyper = false
                if !ok || reply == "updated" {
                    hyperUpgrade = reply
                    showHyper = true
                }
            }
            await model.prepare()
        }
    }

    @ViewBuilder private var scriptSetup: some View {
        if model.phase == .ready {
            SettingsWindow(model: editor)
        } else {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                    Text(installed ? "Set up Script Shortcut" : "Install ChordRunner")
                        .font(.title2.weight(.semibold))
                }
                if !installed {
                    Text("Run Install ChordRunner.pkg, then open ChordRunner from Applications.")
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
                    case .install, .approval, .attention:
                        if model.phase == .install {
                            Text("Connect your Magic Keyboard by USB. Click **Continue** to register the keyboard helper.")
                            Text("The helper runs as root to detect your shortcut. Your script runs as you, even when your Mac is locked.")
                                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        } else if model.phase == .approval {
                            LoginItemsGuide(returnStep: Text("Return to ChordRunner. Click **Continue** if it’s still shown."))
                        } else {
                            Text(model.message).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        }
                        HStack {
                            if model.phase == .attention && model.message.contains("Login Items") {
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
            .focusedSceneValue(\.canUninstall, model.phase == .install || model.phase == .approval || model.phase == .attention)
            .onChange(of: scenePhase) { _, phase in
                if phase == .active && model.checkLoginItemsOnReturn {
                    Task { await model.prepare() }
                }
            }
        }
    }
}

struct LoginItemsGuide: View {
    let returnStep: Text

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            Text("Allow background activity").font(.headline).accessibilityAddTraits(.isHeader)
            Divider()
            HStack {
                PermissionStep(1, Text("Open **General → Login Items & Extensions** in System Settings."))
                Spacer(minLength: 8)
                Button("Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            PermissionStep(2, Text("Turn on **ChordRunner** under **App Background Activity**. Leave **Open at Login** unchanged."))
            PermissionStep(3, returnStep)
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(16).background(.background, in: RoundedRectangle(cornerRadius: 12))
    }
}
