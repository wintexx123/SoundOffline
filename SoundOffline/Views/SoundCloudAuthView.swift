import SwiftUI

struct SoundCloudAuthView: View {
    @EnvironmentObject var soundcloud: SoundCloudDownloader
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var tokenInput: String = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            ZStack {
                SCTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 40))
                                .foregroundColor(SCTheme.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Вход через SoundCloud Token")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                Text(soundcloud.isLoggedIn ? "Аккаунт: \(soundcloud.username)" : "Подтянет твои лайки и плейлисты")
                                    .font(.system(size: 13))
                                    .foregroundColor(SCTheme.textSecondary)
                            }
                        }
                        .padding(.top, 8)

                        VStack(alignment: .leading, spacing: 8) {
                            Text("ВСТАВЬ OAUTH_TOKEN")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)

                            TextEditor(text: $tokenInput)
                                .frame(height: 110)
                                .padding(8)
                                .scrollContentBackground(.hidden)
                                .background(SCTheme.surface)
                                .cornerRadius(10)
                                .foregroundColor(.white)
                                .font(.system(size: 13, design: .monospaced))
                                .autocorrectionDisabled()
                                .textInputAutocapitalization(.never)
                        }

                        Button {
                            Task {
                                errorText = nil
                                do {
                                    try await soundcloud.loginAndSync(token: tokenInput, library: library)
                                    dismiss()
                                } catch {
                                    errorText = error.localizedDescription
                                }
                            }
                        } label: {
                            HStack {
                                if soundcloud.isDownloading {
                                    ProgressView().tint(.white)
                                }
                                Text(soundcloud.isDownloading ? soundcloud.statusMessage : "Войти и загрузить треки")
                                    .fontWeight(.bold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || soundcloud.isDownloading ? SCTheme.surfaceElevated : SCTheme.orange)
                            .foregroundColor(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || soundcloud.isDownloading ? .white : SCTheme.onAccent)
                            .cornerRadius(24)
                        }
                        .disabled(tokenInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || soundcloud.isDownloading)

                        if let err = errorText {
                            Text(err)
                                .font(.system(size: 13))
                                .foregroundColor(.red)
                                .padding()
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.12))
                                .cornerRadius(8)
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Как получить oauth_token:")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundColor(.white)
                            Text("1. Открой soundcloud.com в браузере на Mac и войди.\n2. Нажми Cmd + Option + I.\n3. Вкладка Application (или Storage) → Cookies → soundcloud.com.\n4. Скопируй значение строки oauth_token и вставь сюда.")
                                .font(.system(size: 13))
                                .foregroundColor(SCTheme.textSecondary)
                                .lineSpacing(4)
                        }
                        .padding()
                        .background(SCTheme.surface)
                        .cornerRadius(10)
                    }
                    .padding()
                }
            }
            .navigationTitle("SoundCloud Токен")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Закрыть") { dismiss() }
                        .foregroundColor(SCTheme.orange)
                }
            }
            .onAppear {
                if tokenInput.isEmpty && !soundcloud.oauthToken.isEmpty {
                    tokenInput = soundcloud.oauthToken
                }
            }
        }
    }
}
