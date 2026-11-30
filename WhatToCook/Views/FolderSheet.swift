import SwiftUI
import UniformTypeIdentifiers

/// Where the recipes live. The first run opens it and it cannot be closed without a choice; Settings opens it again.
struct FolderSheet: View {
    @Environment(AppSession.self) private var session
    @State private var choosing = false
    @State private var working = false
    @State private var failure: String?

    private static var isPhone: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    var body: some View {
        let setup = session.setup
        let firstRun = session.needsFolder
        VStack(alignment: .leading, spacing: 12) {
            Text("Tarifleri nerede tutalım?")
                .font(.title2.weight(.semibold))
            #if os(iOS)
            Text("Tarifleri iCloud Drive'daki “What to Cook” klasöründe tut. Klasörü bir kez seçmen yeter.")
                .foregroundStyle(.secondary)
            #else
            Text("Tarifler birkaç küçük dosyadır; iCloud Drive'da diğer cihazlarına da ulaşır.")
                .foregroundStyle(.secondary)
            #endif
            if firstRun, let lost = setup.lost {
                Text(lost.sentence)
                    .accessibilityIdentifier("folder-lost")
            }
            if !setup.canChoose {
                Text("Bu çalıştırma tarifleri sabit bir klasörde tutuyor.").foregroundStyle(.secondary)
            } else if !Self.isPhone, !setup.showsICloudButton {
                Text("Bu Mac'te iCloud Drive yok.").foregroundStyle(.secondary)
            }
            if !firstRun, let folder = session.folder {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Şimdiki klasör").font(.caption).foregroundStyle(.secondary)
                    Text(folder.path).textSelection(.enabled)
                }
                .padding(.top, 4)
                if setup.canChoose {
                    Text("Eski klasördeki dosyalar orada kalır.").foregroundStyle(.secondary)
                }
            }
            if let failure {
                Text(failure).foregroundStyle(Palette.sumak).accessibilityIdentifier("folder-failure")
            }
            #if os(iOS)
            VStack(spacing: 12) {
                Button { choosing = true } label: {
                    Text("Klasör seç…").frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.glassProminent)
                .tint(Palette.pulbiberFill)
                .disabled(!setup.canChoose || working)
                if !firstRun {
                    Button("Vazgeç") { session.showsFolderSheet = false }
                        .frame(minHeight: 44)
                }
            }
            .padding(.top, 8)
            #else
            HStack {
                if !firstRun {
                    Button("Vazgeç") { session.showsFolderSheet = false }
                        .keyboardShortcut(.cancelAction)
                }
                Spacer()
                Button("Klasör seç…") { choosing = true }
                    .disabled(!setup.canChoose || working)
                if setup.showsICloudButton {
                    Button("iCloud Drive'ı kullan") { run { try await session.useICloudDrive() } }
                        .buttonStyle(.glassProminent)
                        .tint(Palette.pulbiberFill)
                        #if os(macOS)
                        .keyboardShortcut(.defaultAction)
                        #endif
                        .disabled(working)
                }
            }
            .padding(.top, 8)
            #endif
        }
        #if os(macOS)
        .fixedSize(horizontal: false, vertical: true)
        .padding(24)
        .frame(width: 460)
        #else
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .presentationDetents([.medium, .large])
        #endif
        .interactiveDismissDisabled(firstRun)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let folder): run { try await session.useFolder(folder) }
            case .failure(let error): failure = error.localizedDescription
            }
        }
    }

    /// One choice at a time; a failure is said in the sheet, which stays open.
    private func run(_ action: @escaping () async throws -> Void) {
        working = true
        failure = nil
        Task {
            defer { working = false }
            do { try await action() } catch { failure = error.localizedDescription }
        }
    }
}
