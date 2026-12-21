import SwiftUI
import Carbon.HIToolbox

struct ChordRunnerApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("ChordRunner", id: "settings") {
            LaunchWindow()
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
            UninstallCommands()
        }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
}

struct SettingsWindow: View {
    @ObservedObject var model: Editor
    @Environment(\.scenePhase) private var phase
    @Environment(\.dismiss) private var dismiss
    @FocusState private var editingPath: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text("ChordRunner").font(.title2.weight(.semibold))
                    Text("USB Magic Keyboard").foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(model.ready ? Color.green : Color.orange).frame(width: 8, height: 8)
                    Text(model.title).foregroundStyle(.secondary)
                }.help(model.listenerHelp)
            }
            if model.needsAccess {
                permissionStep
            } else {
                shortcutEditor
            }
        }
        .padding(22).frame(width: 528)
        .focusedSceneValue(\.canUninstall, !model.busy && !model.recording && !model.checking)
        .onAppear { model.load(); editingPath = false }
        .onDisappear { model.cancel() }
        .onChange(of: phase) { _, phase in
            if phase == .active { Task { await model.refresh(recheck: true) } } else { model.cancel() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if model.recording { model.cancel() }
        }
        .task {
            await model.refresh()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled { await model.refresh() }
            }
        }
    }

    @ViewBuilder private var permissionStep: some View {
        if model.checkingAccess {
            ProgressView("Checking Input Monitoring…").controlSize(.small)
        } else {
            if model.access == "granted" {
                Text("Input Monitoring is on for **ChordRunnerHelper**, but the keyboard still denied access.")
            } else {
                VStack(alignment: .leading, spacing: 13) {
                    Text("Allow Input Monitoring").font(.headline).accessibilityAddTraits(.isHeader)
                    Divider()
                    HStack {
                        PermissionStep(1, Text("Use this button to open **Privacy & Security → Input Monitoring**."))
                        Spacer(minLength: 8)
                        Button(model.requested ? "Open Input Monitoring…" : "Allow Input Monitoring…") {
                            Task { await model.checkAccess(request: true) }
                        }.keyboardShortcut(.defaultAction)
                    }
                    PermissionStep(2, Text("Turn on **ChordRunnerHelper** and confirm if macOS asks. If the switch is locked, contact your administrator."))
                    PermissionStep(3, Text("Return to **ChordRunner**. It checks access automatically."))
                    PermissionNote("Input Monitoring lets the helper read keyboard input. It checks for your shortcut and sends only the time of a match to the script runner.")
                    Divider()
                    MissingAppHelp(app: URL(fileURLWithPath: Layout.installed.path(Layout.app)))
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(16).background(.background, in: RoundedRectangle(cornerRadius: 12))
            }
            if model.inputDenied {
                Text(model.detail).foregroundStyle(.red).textSelection(.enabled)
            }
            if model.detail == ListenerReport.restart {
                Text(model.detail).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            if let message = model.accessError {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
            if let message = model.error {
                Text(message).foregroundStyle(.red).textSelection(.enabled)
            }
            HStack {
                if model.canDisableSavedAccess {
                    Button("Disable Locked Access") { Task { await model.disableSavedAccess() } }
                        .help("Turn off locked access for the saved script without granting Input Monitoring.")
                } else if model.savedAccessOff {
                    Text("Saved for unlocked use only.").foregroundStyle(.secondary)
                }
                Spacer()
                if model.conflict { Button("Reload") { model.load(force: true) } }
                Button("Quit") { dismiss() }.keyboardShortcut(.cancelAction)
                if model.access == "granted" {
                    Button("Try Again") { Task { await model.checkAccess(retry: true) } }
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
    }

    @ViewBuilder private var shortcutEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Label("Keyboard shortcut", systemImage: "keyboard")
                Spacer()
                Button {
                    editingPath = false
                    if model.recording { model.cancel() } else { model.record() }
                } label: {
                    HStack(spacing: 8) {
                        Text(model.recording ? "Cancel recording" : Recorder.display(model.chord))
                            .font(.system(size: 14, weight: .medium))
                        if !model.recording && !model.chord.isEmpty {
                            Image(systemName: "pencil").foregroundStyle(.secondary)
                        }
                    }.frame(minWidth: 112)
                }
                .controlSize(.large)
                .help("Click, then press the new shortcut")
                .disabled(model.busy || model.reviewing)
            }
            if model.recording {
                Text("Press your shortcut. Esc cancels.").foregroundStyle(.tint)
            } else if Shortcut(model.chord)?.supportsHyper == true {
                Text("Hold your enabled Hyper key and press the last key on the same USB Magic Keyboard. The physical key (for example K) can reach the password field when locked.")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("Press a letter or digit with at least two modifiers, including Control (⌃) or Command (⌘). For example, ⌃⌥⌘J.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Divider()
            Label("Script", systemImage: "terminal")
            HStack {
                TextField("Absolute path to an executable", text: $model.path)
                    .textFieldStyle(.roundedBorder).focused($editingPath)
                    .help(model.path)
                Button("Choose…") { choose() }
            }.disabled(model.recording || model.busy || model.reviewing)
            if !model.path.isEmpty { lockedAccess }
        }
        .padding(16)
        .background(.background, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
        if model.busy {
            ProgressView("macOS may take a moment to refresh background services. Approve Login Items if prompted.")
                .controlSize(.small).font(.callout)
        } else if model.needsLoginApproval {
            LoginItemsGuide(returnStep: Text("Return to ChordRunner and click **Save**."))
        } else if !model.recording && model.chord.isEmpty && model.path.isEmpty {
            Text("Click **Record shortcut** first. You can test it before choosing a script.")
                .foregroundStyle(.secondary)
        } else if model.testAvailable {
            HStack {
                Button(model.path.isEmpty ? "Use Test Script" : "Start Fresh Test") { Task { await model.save(test: true) } }
                Text("Saves /usr/bin/true for a harmless test and clears the last result.").font(.callout)
            }
        } else if model.canSave && !model.launchFailed && !model.needsRestart && !model.approvalBlocked {
            Text("Click **Save**, then look for **Listening**. Saving won’t run the script.")
                .foregroundStyle(.secondary)
        }
        if model.launchFailed {
            Text(model.detail).foregroundStyle(.red).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            if !model.needsLoginApproval {
                HStack {
                    Button("Repair Listener") { Task { await model.repair() } }
                        .disabled(model.busy || model.recording || model.conflict)
                    Text("Uses your saved settings. macOS may ask for approval again.").font(.callout)
                }
            }
        } else if model.approvalBlocked || model.needsRestart || model.detail == ListenerReport.restart {
            Text(model.listenerHelp).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        } else if let message = model.testMessage {
            Text(message).textSelection(.enabled)
        } else if model.online && model.detail != "Listening" {
            Text(model.listenerHelp).textSelection(.enabled)
        } else if KeyboardStatus.isFailure(model.detail) {
            Text(model.detail).foregroundStyle(.red).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
        if let error = model.error, !model.needsLoginApproval {
            Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
        }
        HStack {
            if model.conflict {
                Button("Reload") { model.load(force: true) }
            } else if model.saved {
                Label("Saved", systemImage: "checkmark").foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel") { model.cancel(); dismiss() }.keyboardShortcut(.cancelAction).disabled(model.busy)
            Button("Save") { Task { await model.save() } }
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canSave)
        }
    }

    private var lockedAccess: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("Allow while Mac is locked", isOn: Binding(
                    get: { model.allowsLocked },
                    set: { enabled in
                        if enabled { Task { await model.requestReview() } }
                        else { model.disallowLocked() }
                    }
                ))
                Spacer()
                if model.reviewing {
                    ProgressView().controlSize(.small)
                } else if model.allowsLocked {
                    Button("Review Script…") { Task { await model.requestReview() } }
                }
            }
            .disabled(!model.canReview)
            if model.needsMigration {
                Text("Your saved shortcut is set to unlocked use only. Turn this on to review and approve the script, then save. Or keep it off.")
                Button("Keep Unlocked Only") { Task { await model.save(keepUnlocked: true) } }
                    .disabled(!model.canReview)
            } else if model.approvalBlocked || model.needsRestart || model.detail == ListenerReport.restart {
                EmptyView()
            } else if model.savedUnlockedOnly {
                Text("Unlocked only. Turn this on to review the script for locked use.")
            } else if model.allowsLocked {
                Text("Anyone at this keyboard can run the script as you while your Mac is locked.")
            } else {
                Text("Save with this off to run the script only while unlocked.")
            }
        }
        .font(.callout)
        .sheet(item: $model.review) { snapshot in
            VStack(alignment: .leading, spacing: 12) {
                Text("Allow this version while locked?").font(.headline)
                Text(verbatim: snapshot.path).textSelection(.enabled)
                if let preview = snapshot.preview {
                    ScrollView {
                        Text(verbatim: preview).font(.system(.body, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
                    }.frame(height: 240).padding(8).background(.background)
                } else {
                    Text("System executable")
                    Text(verbatim: snapshot.systemPath ?? snapshot.path).textSelection(.enabled)
                }
                Text(verbatim: snapshot.fingerprint).textSelection(.enabled).font(.caption.monospaced())
                Text("Anyone at this keyboard can run this as you while locked. Check the commands and any files they load. Only this executable is checked for changes.")
                Text("Click Save in the main window to apply your choice.").foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    Button("Cancel") { model.review = nil }.keyboardShortcut(.cancelAction)
                    Button("Allow This Version") { model.approve(snapshot) }
                }
            }.padding(20).frame(width: 490)
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose an executable script"
        panel.prompt = "Choose"
        panel.canChooseDirectories = false
        panel.showsHiddenFiles = true
        if model.path.hasPrefix("/") {
            panel.directoryURL = URL(fileURLWithPath: model.path).deletingLastPathComponent()
        }
        if panel.runModal() == .OK, let url = panel.url {
            model.path = url.path
        }
    }
}
