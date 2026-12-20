import SwiftUI
import ServiceManagement

struct HyperPanel: View {
    @Environment(\.scenePhase) private var phase
    @State private var draft = HyperSettings()
    @State private var saved = HyperSettings()
    @State private var status = "Checking…"
    @State private var error: String?
    @State private var setupPanes = Set<HyperPermission>()
    @Binding var upgrade: String?
    @Binding var busy: Bool
    @State private var ready = false
    @State private var generation = 0
    private let file = Settings.folder.appendingPathComponent("hyper.json")

    private var active: Bool { status.hasPrefix("Active:") }

    private var guide: HyperGuide? { HyperGuide(status: status) }
    private let agent = URL(fileURLWithPath: Layout.installed.path(Layout.hyperApp))

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Image(systemName: "keyboard").font(.title2)
                Text("Hyper Key").font(.title2.weight(.semibold))
                Spacer()
                Toggle("Enable Hyper Key", isOn: edit(\.enabled)).labelsHidden()
                    .toggleStyle(.switch).accessibilityLabel("Enable Hyper Key")
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Use as Hyper Key")
                    Spacer()
                    Picker("Use as Hyper Key", selection: edit(\.key)) {
                        ForEach(HyperKey.choices) { key in Text(key.title).tag(key) }
                    }.labelsHidden().frame(width: 194)
                }
                Divider()
                Text("Hold \(draft.key.title) with another key to send ⌃⌥⌘⇧. macOS handles solo taps.")
                    .fixedSize(horizontal: false, vertical: true)
                if !draft.enabled {
                    Text(draft.key == .caps
                         ? "Hyper Key changes shortcuts across apps. Caps Lock also needs Input Monitoring to tell a tap from a hold."
                         : "Hyper Key needs keyboard control to change shortcuts across apps.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(16).background(.background, in: RoundedRectangle(cornerRadius: 12))
            if let guide {
                HyperPermissionCard(guide: guide, agent: agent).id(guide.permission)
                Label("Return to ChordRunner after approval to check access.", systemImage: "clock")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Label {
                    Text(status).textSelection(.enabled)
                } icon: {
                    Image(systemName: active ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(active ? Color.green : Color.secondary)
                }
                if active {
                    Text("Remapping pauses when locked or during Secure Input. A saved four-modifier Script Shortcut still works with Hyper on a supported USB Magic Keyboard while locked.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if status.contains("Login Items") || error?.contains("Login Items") == true {
                Button("Login Items…") { SMAppService.openSystemSettingsLoginItems() }
            }
            if let error { Text(error).foregroundStyle(.red).textSelection(.enabled) }
            if busy || error != nil || canRetry {
                HStack {
                    if busy { ProgressView().controlSize(.small) }
                    Spacer()
                    if error != nil { Button("Reload") { load() } }
                    if canRetry { Button("Retry Hyper Key") { Task { await save() } } }
                }
            }
        }
        .disabled(busy).padding(22).frame(width: 528)
        .focusedSceneValue(\.canUninstall, !busy)
        .task(id: phase) {
            guard phase == .active else { return }
            if !ready { load() }
            if let result = upgrade {
                upgrade = nil
                if result != "updated" { error = result }
            }
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private var canRetry: Bool {
        ready && saved.enabled && !active && guide == nil && !status.hasPrefix("Waiting")
            && !status.hasPrefix("Paused") && !status.contains("Login Items")
    }

    // Picking a key while off stages the choice without registering a login item.
    private func edit<Value>(_ key: WritableKeyPath<HyperSettings, Value>) -> Binding<Value> {
        Binding(get: { draft[keyPath: key] }, set: { value in
            guard ready, !busy else { return }
            draft[keyPath: key] = value
            if draft != saved && (draft.enabled || saved.enabled) { Task { await save() } }
        })
    }

    private func load() {
        do {
            saved = try HyperSettings.read(file)
            draft = saved
            setupPanes.removeAll()
            ready = true
            error = nil
        } catch { ready = false; self.error = String(describing: error) }
    }

    private func refresh() async {
        guard !busy else { return }
        let current = generation
        let (ok, reply) = await Control.run(["hyper-key", "status"])
        guard !busy, current == generation, !Task.isCancelled else { return }
        status = reply
        if ok && error?.contains("Login Items") == true { error = nil }
        if active || status.hasPrefix("Paused") { setupPanes.removeAll() }
        // macOS 27.3 can record either request without showing an alert.
        // Do not steal focus from a dialog or reopen a dismissed pane.
        if #available(macOS 27.3, *), let guide,
           setupPanes.remove(guide.permission) != nil, NSApp.isActive {
            NSWorkspace.shared.open(guide.settingsURL)
        }
    }

    private func save() async {
        guard !busy else { return }
        guard (try? HyperSettings.read(file)) == saved else {
            error = "Hyper Key settings changed. Reload before saving."
            return
        }
        busy = true
        generation += 1
        let (ok, result) = await Control.run(["hyper-key"] + (draft.enabled ? ["on", draft.key.id] : ["off"]))
        busy = false
        if ok {
            load()
            status = result
            if saved.enabled { setupPanes = Set(HyperPermission.allCases) }
            await refresh()
        } else {
            if let value = try? HyperSettings.read(file) { saved = value; draft = value }
            error = result
            await refresh()
        }
    }
}
