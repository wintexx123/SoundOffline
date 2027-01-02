import SwiftUI
import UniformTypeIdentifiers

struct ImportSheetView: View {
    @EnvironmentObject var library: LibraryStore
    @EnvironmentObject var downloader: SoundCloudDownloader
    @Environment(\.dismiss) private var dismiss

    @State private var showFileImporter = false
    @State private var showFolderImporter = false
    @State private var createPlaylistFromFolder = true
    @State private var playlistName = ""

    @State private var scURL = ""
    @State private var errorMessage: String?
    @State private var successMessage: String?

    var body: some View {
        NavigationStack {
            ZStack {
                SCTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        // Section 1: Local Files / iCloud / AirDrop
                        VStack(alignment: .leading, spacing: 12) {
                            Text("ИЗ ФАЙЛОВ / ICLOUD")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)

                            Button {
                                showFileImporter = true
                            } label: {
                                HStack {
                                    Image(systemName: "doc.badge.plus")
                                        .font(.system(size: 20))
                                        .foregroundColor(SCTheme.orange)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Выбрать аудиофайлы")
                                            .font(.system(size: 16, weight: .semibold))
                                            .foregroundColor(.white)
                                        Text("MP3, M4A, FLAC, WAV, AAC")
                                            .font(.system(size: 12))
                                            .foregroundColor(SCTheme.textSecondary)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .foregroundColor(SCTheme.textMuted)
                                }
                                .padding()
                                .background(SCTheme.surface)
                                .cornerRadius(10)
                            }

                            VStack(spacing: 10) {
                                Button {
                                    showFolderImporter = true
                                } label: {
                                    HStack {
                                        Image(systemName: "folder.badge.plus")
                                            .font(.system(size: 20))
                                            .foregroundColor(SCTheme.orange)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text("Импортировать папку целиком")
                                                .font(.system(size: 16, weight: .semibold))
                                                .foregroundColor(.white)
                                            Text("Удобно для выгруженных лайков или альбома")
                                                .font(.system(size: 12))
                                                .foregroundColor(SCTheme.textSecondary)
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .foregroundColor(SCTheme.textMuted)
                                    }
                                }

                                Toggle("Создать плейлист из папки", isOn: $createPlaylistFromFolder)
                                    .tint(SCTheme.orange)
                                    .font(.system(size: 14))
                                    .foregroundColor(SCTheme.textSecondary)
                            }
                            .padding()
                            .background(SCTheme.surface)
                            .cornerRadius(10)
                        }

                        // Section 2: Direct SoundCloud Track OR Full Playlist Link
                        VStack(alignment: .leading, spacing: 12) {
                            Text("ПО ССЫЛКЕ НА ТРЕК ИЛИ ПЛЕЙЛИСТ SOUNDCLOUD")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)

                            VStack(spacing: 12) {
                                TextField("https://soundcloud.com/... (трек или плейлист)", text: $scURL)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .padding(12)
                                    .background(SCTheme.surfaceElevated)
                                    .cornerRadius(8)
                                    .foregroundColor(.white)

                                Button {
                                    Task {
                                        errorMessage = nil
                                        successMessage = nil
                                        do {
                                            try await downloader.downloadTrack(from: scURL, library: library)
                                            successMessage = downloader.statusMessage
                                            scURL = ""
                                        } catch {
                                            errorMessage = error.localizedDescription
                                        }
                                    }
                                } label: {
                                    HStack {
                                        if downloader.isDownloading {
                                            ProgressView()
                                                .tint(.white)
                                        } else {
                                            Image(systemName: "arrow.down.circle.fill")
                                        }
                                        Text(downloader.isDownloading ? downloader.statusMessage : "Загрузить трек или весь плейлист")
                                            .fontWeight(.semibold)
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 12)
                                    .background(scURL.isEmpty || downloader.isDownloading ? SCTheme.surfaceElevated : SCTheme.orange)
                                    .foregroundColor(scURL.isEmpty || downloader.isDownloading ? .white : SCTheme.onAccent)
                                    .cornerRadius(8)
                                }
                                .disabled(scURL.isEmpty || downloader.isDownloading)

                                DisclosureGroup("Настройки client_id (если нужно)") {
                                    TextField("Опциональный client_id", text: $downloader.clientID)
                                        .textInputAutocapitalization(.never)
                                        .autocorrectionDisabled()
                                        .padding(10)
                                        .background(SCTheme.surfaceElevated)
                                        .cornerRadius(6)
                                        .font(.system(size: 13, design: .monospaced))
                                        .padding(.top, 6)
                                }
                                .font(.system(size: 13))
                                .foregroundColor(SCTheme.textSecondary)
                            }
                            .padding()
                            .background(SCTheme.surface)
                            .cornerRadius(10)
                        }

                        if let err = errorMessage {
                            Text(err)
                                .font(.system(size: 13))
                                .foregroundColor(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                                .background(Color.red.opacity(0.12))
                                .cornerRadius(8)
                        }

                        if let ok = successMessage {
                            Text(ok)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundColor(.green)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding()
                                .background(Color.green.opacity(0.12))
                                .cornerRadius(8)
                        }
                    }
                    .padding()
                }
            }
            .navigationTitle("Добавить музыку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") {
                        dismiss()
                    }
                    .foregroundColor(SCTheme.orange)
                    .fontWeight(.semibold)
                }
            }
            .fileImporter(
                isPresented: $showFileImporter,
                allowedContentTypes: [.audio],
                allowsMultipleSelection: true
            ) { result in
                if case .success(let urls) = result {
                    Task {
                        let count = await library.importURLs(urls)
                        successMessage = "Добавлено треков: \(count)"
                    }
                }
            }
            .fileImporter(
                isPresented: $showFolderImporter,
                allowedContentTypes: [.folder],
                allowsMultipleSelection: false
            ) { result in
                if case .success(let urls) = result, let folderURL = urls.first {
                    Task {
                        let pName = createPlaylistFromFolder ? folderURL.lastPathComponent : nil
                        let count = await library.importURLs([folderURL], intoPlaylistNamed: pName)
                        successMessage = "Импортировано треков из папки: \(count)"
                    }
                }
            }
        }
    }
}
