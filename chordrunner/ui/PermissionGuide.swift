import SwiftUI

struct PermissionStep: View {
    let number: Int
    let text: Text

    init(_ number: Int, _ text: Text) {
        self.number = number
        self.text = text
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)").font(.callout.weight(.semibold)).foregroundStyle(Color.accentColor)
                .frame(width: 20, height: 20).background(Color.accentColor.opacity(0.12), in: Circle())
            text.fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

struct PermissionNote: View {
    let text: LocalizedStringKey

    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "hand.raised").accessibilityHidden(true)
            Text(text)
        }
        .font(.callout).foregroundStyle(.secondary)
    }
}

struct MissingAppHelp: View {
    let app: URL
    private var name: String { app.deletingPathExtension().lastPathComponent }

    var body: some View {
        DisclosureGroup("Can’t find \(name)?") {
            VStack(alignment: .leading, spacing: 8) {
                Text("Click **Copy App Path**. In Settings, click **+**, then **Choose App…** if shown. Press **⇧⌘G**, paste the path and press **Return**. Select **\(name)**.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Copy App Path") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(app.path, forType: .string)
                    }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([app]) }
                }
            }
            .padding(.top, 6)
        }
        .font(.callout)
    }
}
