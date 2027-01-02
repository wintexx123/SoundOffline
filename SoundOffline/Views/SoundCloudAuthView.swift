import SwiftUI
import WebKit

struct SoundCloudAuthView: View {
    @EnvironmentObject var soundcloud: SoundCloudDownloader
    @EnvironmentObject var library: LibraryStore
    @Environment(\.dismiss) private var dismiss

    @State private var tokenInput: String = ""
    @State private var errorText: String?
    @State private var showWebLogin = false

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
                                Text("Аккаунт SoundCloud")
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(.white)
                                Text(soundcloud.isLoggedIn
                                     ? (soundcloud.hasActiveOAuthSession
                                        ? "Аккаунт: \(soundcloud.username) (полный доступ активен)"
                                        : "Аккаунт: \(soundcloud.username) (для закрытых плейлистов обнови вход)")
                                     : "Подтянет все твои лайки и плейлисты")
                                    .font(.system(size: 13))
                                    .foregroundColor(SCTheme.textSecondary)
                            }
                        }
                        .padding(.top, 8)

                        // Primary Option: Sign in directly on iPhone without Mac DevTools!
                        VStack(alignment: .leading, spacing: 10) {
                            Text("БЫСТРЫЙ ВХОД ПРЯМО С IPHONE (ДЛЯ ЗАКРЫТЫХ ПЛЕЙЛИСТОВ)")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)

                            Button {
                                showWebLogin = true
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: "person.badge.key.fill")
                                        .font(.system(size: 17, weight: .bold))
                                    Text("Войти в SoundCloud через браузер")
                                        .fontWeight(.bold)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(SCTheme.orange)
                                .foregroundColor(SCTheme.onAccent)
                                .cornerRadius(24)
                            }
                            .disabled(soundcloud.isDownloading)

                            Text("Откроется окно SoundCloud — войди в аккаунт, и приложение само заберёт свежий токен и загрузит все треки из закрытых плейлистов (например, «дота»).")
                                .font(.system(size: 12))
                                .foregroundColor(SCTheme.textSecondary)
                        }
                        .padding(14)
                        .background(SCTheme.surface)
                        .cornerRadius(12)

                        // Secondary Option: Paste oauth_token or profile URL manually
                        VStack(alignment: .leading, spacing: 8) {
                            Text("ИЛИ ВСТАВЬ OAUTH_TOKEN / ССЫЛКУ НА ПРОФИЛЬ")
                                .font(.system(size: 11.5, weight: .bold))
                                .foregroundColor(SCTheme.textSecondary)

                            TextEditor(text: $tokenInput)
                                .frame(height: 92)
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
                                    ProgressView().tint(SCTheme.onAccent)
                                }
                                Text(soundcloud.isDownloading ? soundcloud.statusMessage : "Синхронизировать по токену / ссылке")
                                    .fontWeight(.bold)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 13)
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
                    }
                    .padding()
                }
            }
            .navigationTitle("SoundCloud Синк")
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
            .sheet(isPresented: $showWebLogin) {
                SoundCloudWebLoginSheet { capturedToken in
                    showWebLogin = false
                    tokenInput = capturedToken
                    Task {
                        errorText = nil
                        do {
                            try await soundcloud.loginAndSync(token: capturedToken, library: library)
                            dismiss()
                        } catch {
                            errorText = error.localizedDescription
                        }
                    }
                }
            }
        }
    }
}

private struct SoundCloudWebLoginSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onTokenCaptured: (String) -> Void

    @State private var didCapture = false

    var body: some View {
        NavigationStack {
            SoundCloudWebViewRepresentable { token in
                guard !didCapture else { return }
                didCapture = true
                onTokenCaptured(token)
            }
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Вход в SoundCloud")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Отмена") { dismiss() }
                        .foregroundColor(SCTheme.orange)
                }
            }
        }
    }
}

private struct SoundCloudWebViewRepresentable: UIViewRepresentable {
    let onTokenFound: (String) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTokenFound: onTokenFound)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = context.coordinator
        context.coordinator.startPollingCookies(in: webView)
        if let url = URL(string: "https://soundcloud.com/signin") {
            webView.load(URLRequest(url: url))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        coordinator.stopPolling()
    }

    final class Coordinator: NSObject, WKNavigationDelegate {
        let onTokenFound: (String) -> Void
        private var timer: Timer?
        private var delivered = false

        init(onTokenFound: @escaping (String) -> Void) {
            self.onTokenFound = onTokenFound
        }

        func startPollingCookies(in webView: WKWebView) {
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 0.8, repeats: true) { [weak self, weak webView] _ in
                guard let self, !self.delivered, let store = webView?.configuration.websiteDataStore.httpCookieStore else { return }
                store.getAllCookies { cookies in
                    if let cookie = cookies.first(where: { $0.name == "oauth_token" && $0.domain.contains("soundcloud.com") && !$0.value.isEmpty }) {
                        DispatchQueue.main.async {
                            guard !self.delivered else { return }
                            self.delivered = true
                            self.stopPolling()
                            self.onTokenFound(cookie.value)
                        }
                    }
                }
            }
        }

        func stopPolling() {
            timer?.invalidate()
            timer = nil
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            webView.configuration.websiteDataStore.httpCookieStore.getAllCookies { [weak self] cookies in
                guard let self, !self.delivered else { return }
                if let cookie = cookies.first(where: { $0.name == "oauth_token" && $0.domain.contains("soundcloud.com") && !$0.value.isEmpty }) {
                    DispatchQueue.main.async {
                        guard !self.delivered else { return }
                        self.delivered = true
                        self.stopPolling()
                        self.onTokenFound(cookie.value)
                    }
                }
            }
        }
    }
}
