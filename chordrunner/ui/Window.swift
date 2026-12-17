import SwiftUI
import Carbon.HIToolbox

@main
struct ChordRunnerApp: App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    var body: some Scene {
        Window("ChordRunner", id: "settings") {
            SettingsWindow()
        }
        .windowResizability(.contentSize)
        .commands { CommandGroup(replacing: .newItem) {} }
    }
}

final class Delegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationDidFinishLaunching(_ notification: Notification) { NSApp.activate(ignoringOtherApps: true) }
}

struct SettingsWindow: View {
    @StateObject private var model = Editor()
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
                    Circle().fill(model.online ? Color.green : Color.orange).frame(width: 8, height: 8)
                    Text(model.status).foregroundStyle(.secondary)
                }.help(model.detail)
            }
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
                    .disabled(model.busy)
                }
                if model.recording {
                    Text("Press your shortcut. Esc cancels.").foregroundStyle(.tint)
                } else {
                    Text("Use a letter or digit with at least two modifiers, including ⌃ or ⌘.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Divider()
                Label("Script", systemImage: "terminal")
                HStack {
                    TextField("Absolute path to an executable", text: $model.path)
                        .textFieldStyle(.roundedBorder).focused($editingPath)
                        .help(model.path)
                    Button("Choose…") { choose() }
                }.disabled(model.recording || model.busy)
            }
            .padding(16)
            .background(.background, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(.quaternary))
            Text("Anyone at this keyboard can run the script while your Mac is locked.")
                .foregroundStyle(.secondary).font(.callout)
            if let error = model.error {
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
                Button("Save") { model.save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!model.canSave)
            }
        }
        .padding(22).frame(width: 528)
        .onAppear { model.load(force: true); editingPath = false }
        .onDisappear { model.cancel() }
        .onChange(of: phase) { _, phase in
            if phase == .active { model.load() } else { model.cancel() }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { _ in
            if model.recording { model.cancel() }
        }
        .task {
            while !Task.isCancelled {
                await model.refresh()
                try? await Task.sleep(for: .seconds(4))
            }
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
