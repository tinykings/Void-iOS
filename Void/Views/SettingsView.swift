import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @EnvironmentObject private var store: LibraryStore
    @Environment(\.dismiss) private var dismiss
    @AppStorage(DisplaySettings.showTitlesKey) private var showTitles = DisplaySettings.showTitlesDefault
    @AppStorage(DisplaySettings.showStreamingProvidersKey) private var showStreamingProviders = false
    @AppStorage(DisplaySettings.showGamePricesKey) private var showGamePrices = false
    @AppStorage(ReleaseNotifier.enabledKey) private var notify = false
    @State private var notificationsDenied = false
    @State private var exporting = false
    @State private var exportDocument = LibraryTextDocument(text: "")
    @State private var exportError: String?
    @State private var keyDraft = ""
    @State private var keyMessage: String?
    @State private var checkingKey = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Link(destination: URL(string: "https://void.tinyk.ing/app/")!) {
                        VStack(spacing: 10) {
                            Image("Logo")
                                .resizable()
                                .frame(width: 88, height: 88)
                                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.voidBorder))
                                .accessibilityHidden(true)
                            Text("[void] on the web").font(.subheadline.weight(.semibold))
                            Text("void.tinyk.ing/app").font(.caption).foregroundStyle(Color.voidSilver)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                    }
                    .accessibilityLabel("Open [void] on the web")
                }

                Section {
                    ForEach(MediaType.allCases, id: \.self) { type in
                        Toggle(type.label, isOn: Binding(
                            get: { store.enabledTypes.contains(type) },
                            set: { on in
                                if on { store.enabledTypes.insert(type) }
                                else if store.enabledTypes.count > 1 { store.enabledTypes.remove(type) }
                            }))
                    }
                } header: {
                    Text("Track")
                } footer: {
                    Text("Turned-off types are hidden everywhere but stay in your library.")
                }

                Section {
                    Toggle("Show Titles", isOn: $showTitles)
                } header: {
                    Text("Display")
                } footer: {
                    Text("Names under the posters on your Playlist and History. Search always shows them.")
                }

                if store.enabledTypes.contains(.movie) || store.enabledTypes.contains(.tv) {
                    Section {
                        Toggle("Show Streaming Providers", isOn: $showStreamingProviders)
                    } footer: {
                        Text("Show up to three US streaming services under each movie or show on your Playlist. Data from JustWatch.")
                    }
                }

                if store.enabledTypes.contains(.game) {
                    Section {
                        ForEach(GamePlatform.allCases, id: \.self) { platform in
                            Toggle(platform.rawValue, isOn: Binding(
                                get: { store.enabledPlatforms.contains(platform) },
                                set: { enabled in
                                    if enabled { store.enabledPlatforms.insert(platform) }
                                    else { store.enabledPlatforms.remove(platform) }
                                }))
                        }
                    } header: {
                        Text("Game Platforms")
                    } footer: {
                        Text("Search and Trending show games on any selected platform. Saved games stay in your library.")
                    }

                    Section {
                        Toggle("Show Game Prices", isOn: $showGamePrices)
                        DisclosureGroup("Steam Price API Key") { keySettings }
                    } footer: {
                        Text("Show the lowest US price under each Playlist game. Prices are available for Steam and iOS when enabled.")
                    }
                }

                Section {
                    Toggle("New Episodes and Releases", isOn: $notify)
                    if notificationsDenied {
                        Button("Allow Notifications in Settings") {
                            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                        }
                    }
                } header: {
                    Text("Notifications")
                } footer: {
                    Text(notificationsDenied
                         ? "Notifications for [void] are turned off in the Settings app."
                         : "A reminder at 9 AM on the day a show on your Playlist has a new episode, or a movie or game on it comes out.")
                }
                .onChange(of: notify) { _, on in
                    Task {
                        if on, !(await ReleaseNotifier.requestPermission()) {
                            notify = false
                            notificationsDenied = await ReleaseNotifier.isDenied()
                        }
                        await ReleaseNotifier.reschedule(store)
                    }
                }
                // On but blocked in the Settings app since: say so, with the way back.
                .task { if notify { notificationsDenied = await ReleaseNotifier.isDenied() } }

                Section {
                    LabeledContent("Status", value: store.sync.isActive ? "On" : "Waiting for iCloud")
                    if let last = store.library.lastSync {
                        LabeledContent("Last synced", value: last.formatted(date: .abbreviated, time: .shortened))
                    }
                    if store.sync.isActive && store.library.pendingCount > 0 {
                        LabeledContent("Changes waiting", value: "\(store.library.pendingCount)")
                    }
                    if !store.sync.status.isEmpty {
                        Text(store.sync.status).font(.footnote).foregroundStyle(Color.voidSilver)
                    }
                    Button {
                        Task { await store.refresh() }
                    } label: {
                        HStack {
                            Text("Sync Now")
                            if store.sync.busy || store.refreshing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(store.sync.busy || store.refreshing)
                } header: {
                    Text("iCloud")
                } footer: {
                    Text("Your library syncs through your private iCloud database with your other devices and with [void] on the web at void.tinyk.ing/app (sign in with the same Apple Account).")
                }

                Section {
                    Button {
                        exportDocument = LibraryTextDocument(text: store.library.exportText)
                        exporting = true
                    } label: {
                        Label("Export Library", systemImage: "square.and.arrow.up")
                    }
                } footer: {
                    Text("Save your favorites, playlist, and history as a text file, including hidden media types. Favorites are listed first.")
                }

                Section("About") {
                    LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                    Link("Privacy Policy", destination: URL(string: "https://void.tinyk.ing/privacy.html")!)
                    Text("Movie and show data from TMDB. This product uses the TMDB API but is not endorsed or certified by TMDB. Streaming data from JustWatch. Game data from IGDB, HowLongToBeat and the App Store. Steam game prices from GG.deals.")
                        .font(.footnote).foregroundStyle(Color.voidSilver)
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .fileExporter(isPresented: $exporting, document: exportDocument,
                          contentType: .plainText, defaultFilename: "void-library.txt") { result in
                if case .failure(let error) = result { exportError = error.localizedDescription }
            }
            .alert("Export Failed", isPresented: Binding(
                get: { exportError != nil }, set: { if !$0 { exportError = nil } }
            )) {
                Button("OK", role: .cancel) { exportError = nil }
            } message: {
                Text(exportError ?? "")
            }
            .voidScreen()
        }
    }

    // Optional: the user's own GG.deals key, so their prices don't share the app's
    // allowance with everyone else.
    @ViewBuilder private var keySettings: some View {
        if store.ggDealsKey != nil {
            LabeledContent("API Key", value: "Added")
            Button("Remove Key", role: .destructive) {
                Task { await store.removeGGDealsKey(); keyMessage = nil }
            }
        } else {
            SecureField("API Key", text: $keyDraft)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.password)
            Button {
                Task { await saveKey() }
            } label: {
                HStack {
                    Text("Add Key")
                    if checkingKey { Spacer(); ProgressView() }
                }
            }
            .disabled(checkingKey || keyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            Link(destination: URL(string: "https://gg.deals/api/")!) {
                Label("Get a Key from GG.deals", systemImage: "arrow.up.right")
            }
        }
        if let keyMessage {
            Text(keyMessage).font(.footnote).foregroundStyle(Color.voidSilver)
        }
        Text(store.ggDealsKey != nil
             ? "Steam game prices come straight from GG.deals with your key. It's kept in your iCloud Keychain."
             : "Optional, for Steam game prices. Without a key, prices use a key shared by everyone using [void], which can get busy. Sign in at GG.deals to get your own free key.")
            .font(.footnote).foregroundStyle(Color.voidSilver)
    }

    @MainActor private func saveKey() async {
        checkingKey = true
        defer { checkingKey = false }
        do {
            try await store.setGGDealsKey(keyDraft)
            keyDraft = ""
            keyMessage = nil
        } catch {
            keyMessage = error.localizedDescription
        }
    }
}

private struct LibraryTextDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents,
              let text = String(data: data, encoding: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.text = text
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
