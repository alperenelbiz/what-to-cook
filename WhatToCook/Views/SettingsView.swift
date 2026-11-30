import SwiftUI

#if os(macOS)
/// Settings (Cmd+,): the folder and a way to change it.
struct SettingsView: View {
    @Environment(AppSession.self) private var session

    var body: some View {
        @Bindable var session = session
        VStack(alignment: .leading, spacing: 12) {
            Text("Tarif klasörü").font(.headline)
            Text(session.folder?.path ?? "Henüz seçilmedi")
                .textSelection(.enabled)
                .foregroundStyle(.secondary)
            Button("Klasörü değiştir…") { session.showsFolderSheet = true }
        }
        .padding(24)
        .frame(width: 460, alignment: .leading)
        .sheet(isPresented: $session.showsFolderSheet) {
            FolderSheet().environment(session)
        }
    }
}
#else
/// Settings on iPhone, a sheet from the Tarifler toolbar: the folder (shown, changed in Files) and the app version.
struct SettingsView: View {
    @Environment(AppSession.self) private var session
    @Environment(\.dismiss) private var dismiss

    private var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(short) (\(build))"
    }

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            Form {
                Section("Klasör") {
                    Text(session.folder?.path ?? "Henüz seçilmedi")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                        .truncationMode(.middle)
                    Button("Klasör seç…") { session.showsFolderSheet = true }
                }
                Section {
                    LabeledContent("Sürüm", value: version)
                }
            }
            .navigationTitle("Ayarlar")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bitti") { dismiss() }
                }
            }
            .sheet(isPresented: $session.showsFolderSheet) {
                FolderSheet().environment(session)
            }
        }
    }
}
#endif
