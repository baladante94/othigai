import SwiftUI

struct EditorView: View {
    @ObservedObject var store = Store.shared
    let showPrompter: () -> Void
    @State private var confirmDelete = false

    var body: some View {
        NavigationSplitView {
            List(selection: $store.selection) {
                ForEach(store.scripts) { script in
                    Text(script.title.isEmpty ? "Untitled" : script.title).tag(script.id)
                }
            }
            .navigationSplitViewColumnWidth(min: 150, ideal: 180)
            .safeAreaInset(edge: .bottom) {
                HStack {
                    Button { store.addScript() } label: { Label("New Script", systemImage: "plus") }
                    Spacer()
                    Button { confirmDelete = true } label: { Image(systemName: "trash") }
                        .disabled(store.current == nil)
                        .help("Delete script")
                }
                .buttonStyle(.borderless)
                .padding(10)
            }
        } detail: {
            if let index = store.scripts.firstIndex(where: { $0.id == store.selection }) {
                VStack(alignment: .leading, spacing: 10) {
                    TextField("Title", text: binding(index, \.title))
                        .textFieldStyle(.plain)
                        .font(.title2.bold())
                    RichEditor(script: store.scripts[index], size: 15, onDark: false)
                        .padding(4)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 10))
                    settings
                }
                .padding(16)
                .id(store.scripts[index].id)
            } else {
                ContentUnavailableView("No script", systemImage: "text.alignleft", description: Text("Create one with New Script."))
            }
        }
        .frame(minWidth: 640, minHeight: 440)
        .confirmationDialog("Delete \"\(store.current?.title ?? "")\"?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) { if let id = store.selection { store.delete(id) } }
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                slider("Speed", $store.speed, 5...150)
                slider("Text size", $store.fontSize, 14...64)
                slider("Background", $store.opacity, 0.05...1)
            }
            HStack {
                Toggle("Hide from screen sharing", isOn: $store.hideFromCapture).toggleStyle(.switch)
                Spacer()
                Button("Show Prompter", action: showPrompter).buttonStyle(.borderedProminent)
            }
            Text("Hiding is not guaranteed. Some capture tools can still see the window, so test your meeting app with a second device first.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func slider(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Slider(value: value, in: range)
        }
    }

    private func binding(_ index: Int, _ path: WritableKeyPath<Script, String>) -> Binding<String> {
        let id = store.scripts[index].id
        return Binding(
            get: { store.scripts.first { $0.id == id }?[keyPath: path] ?? "" },
            set: { value in
                if let i = store.scripts.firstIndex(where: { $0.id == id }) { store.scripts[i][keyPath: path] = value }
            })
    }
}
