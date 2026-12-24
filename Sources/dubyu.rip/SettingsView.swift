import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppViewModel
    @StateObject private var updater = AppUpdateManager.shared

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case downloads = "Downloads"
        case matching = "Matching"
        case appearance = "Appearance"
        case spotify = "Spotify"
        case appleMusic = "Apple Music"
        case soundCloud = "SoundCloud"
        case activityLog = "Activity Log"

        var id: String { rawValue }

        var systemImage: String {
            switch self {
            case .general: return "gearshape"
            case .downloads: return "arrow.down.circle"
            case .matching: return "scope"
            case .appearance: return "paintpalette"
            case .spotify: return "music.note"
            case .appleMusic: return "apple.logo"
            case .soundCloud: return "waveform"
            case .activityLog: return "text.alignleft"
            }
        }
    }

    @State private var selectedTab: SettingsTab = .general
    @State private var resetConfirmText = ""
    @State private var showResetConfirm = false

    // Connection tests
    @State private var spotifyTesting = false
    @State private var spotifyTestResult: String?
    @State private var spotifyTestOK = false
    @State private var appleTesting = false
    @State private var appleTestResult: String?
    @State private var appleTestOK = false

    // Activity log filters
    @State private var logSearch = ""
    @State private var logErrorsOnly = false

    // Spotify inputs
    @State private var spotifyClientId: String = ""
    @State private var spotifyClientSecret: String = ""
    @State private var spotifyStatus: String = ""
    @State private var showSpotifySecret = false
    @State private var redirectUriCopied = false
    @State private var logCopied = false

    // Apple Music inputs
    @State private var appleTeamId: String = ""
    @State private var appleKeyId: String = ""
    @State private var applePrivateKeyPEM: String = ""
    @State private var appleStatus: String = ""

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            HStack(spacing: 0) {
                // Sidebar
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        if let iconURL = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png") ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png"),
                           let nsImg = NSImage(contentsOf: iconURL) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 22, height: 22)
                        }
                        Text("Settings")
                            .font(.headline)
                    }
                    .padding(.horizontal, 10)
                    .padding(.bottom, 10)

                    ForEach(SettingsTab.allCases) { tab in
                        sidebarButton(tab)
                    }

                    Spacer()

                    Button("Done") {
                        model.refreshConfiguredSources()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .keyboardShortcut(.defaultAction)
                    .frame(maxWidth: .infinity)
                }
                .padding(12)
                .frame(width: 170)
                .background(Color.secondary.opacity(0.06))

                Divider()

                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        switch selectedTab {
                        case .general:
                            generalSettingsSection
                        case .downloads:
                            downloadsSection
                        case .matching:
                            matchingSection
                        case .appearance:
                            appearanceSection
                        case .spotify:
                            spotifySettingsSection
                        case .appleMusic:
                            appleMusicSettingsSection
                        case .soundCloud:
                            soundCloudSettingsSection
                        case .activityLog:
                            activityLogSection
                        }
                    }
                    .padding(18)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(width: 740, height: 600)
        .onAppear {
            loadCurrentSecrets()
        }
        .onDisappear {
            model.refreshConfiguredSources()
        }
    }

    private func sidebarButton(_ tab: SettingsTab) -> some View {
        let isOn = selectedTab == tab
        return Button {
            selectedTab = tab
        } label: {
            HStack(spacing: 8) {
                Image(systemName: tab.systemImage)
                    .frame(width: 18)
                Text(tab.rawValue)
                Spacer(minLength: 0)
            }
            .font(.callout.weight(isOn ? .semibold : .regular))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .foregroundStyle(isOn ? Color.white : Color.primary)
            .background(isOn ? Color.accentColor : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func sectionHeader(_ title: String, _ subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline)
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Downloads

    private var downloadsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Downloads", "How tracks are downloaded and what happens when they finish.")

            VStack(alignment: .leading, spacing: 6) {
                Text("Simultaneous downloads")
                    .font(.callout.weight(.medium))
                Picker("Simultaneous downloads", selection: $model.concurrentDownloads) {
                    ForEach(1...4, id: \.self) { n in
                        Text(n == 1 ? "1 (one at a time)" : "\(n)").tag(n)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 320)
                Text("2 is a good balance. Higher values are faster but more likely to be rate-limited.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Divider()

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Put tracks in a folder named after the playlist", isOn: $model.createPlaylistSubfolder)
                Toggle("Load links automatically when pasted or dropped", isOn: $model.autoLoadOnPaste)
                Toggle("Show a notification when downloads finish", isOn: $model.notificationsEnabled)
                Toggle("Play a sound when downloads finish", isOn: $model.playSoundOnFinish)
                Toggle("Show dubyu.rip in the menu bar", isOn: $model.showMenuBarItem)
            }
            .toggleStyle(.switch)
            .controlSize(.small)

            Text("When the menu bar item is on, closing the window keeps the app running in the background.")
                .font(.caption)
                .foregroundStyle(.secondary)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Format & quality")
                    .font(.callout.weight(.medium))
                HStack(spacing: 10) {
                    Picker("Format", selection: $model.format) {
                        ForEach(AudioFormat.allCases) { f in Text(f.label).tag(f) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    Picker("Bitrate", selection: $model.audioBitrate) {
                        ForEach(AudioBitrate.allCases) { b in Text(b.label).tag(b) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    .disabled(!model.format.supportsBitrate)
                }
                Text("Bitrate applies to MP3, AAC and Opus. The source audio is already compressed, so values above ~256 kbps rarely sound better.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Matching

    private var matchingSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Track Matching", "Controls how strictly search results must resemble the original song.")

            Picker("Matching strictness", selection: $model.matchStrictness) {
                ForEach(MatchStrictness.allCases) { m in Text(m.label).tag(m) }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(maxWidth: 320)

            Text(model.matchStrictness.detail)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                Text("How a match is chosen")
                    .font(.caption.weight(.semibold))
                bullet("Length: results are compared with the track's length from the playlist. Anything much longer (long intro, extended cut) or shorter (preview) is rejected.")
                bullet("Version: titles containing live, concert, remix, cover, karaoke, sped up, instrumental and similar words are rejected unless the song itself has that word.")
                bullet("Source: auto-generated “Artist – Topic” uploads and official audio are preferred over music videos and lyric videos.")
                bullet("Fallback: if nothing passes, the search is widened once; if there is still no confident match the track is marked failed so you can pick one with “Choose match…”.")
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))

            Text("Tip: right-click any track and choose “Wrong version — find another…” to blacklist what was downloaded and search again, or “Choose match…” to pick from the results yourself.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Text("•").foregroundStyle(.secondary)
            Text(text)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: - Appearance

    private var appearanceSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            sectionHeader("Appearance", "Make dubyu.rip look the way you like.")

            VStack(alignment: .leading, spacing: 6) {
                Text("Theme").font(.callout.weight(.medium))
                Picker("Theme", selection: $model.appearanceChoice) {
                    ForEach(AppearanceChoice.allCases) { a in Text(a.label).tag(a) }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(maxWidth: 280)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Accent colour").font(.callout.weight(.medium))
                HStack(spacing: 10) {
                    ForEach(AccentChoice.allCases) { choice in
                        Button {
                            model.accentChoice = choice
                        } label: {
                            Circle()
                                .fill(choice.color)
                                .frame(width: 24, height: 24)
                                .overlay(
                                    Circle()
                                        .stroke(Color.primary.opacity(model.accentChoice == choice ? 0.9 : 0), lineWidth: 2)
                                        .padding(-3)
                                )
                        }
                        .buttonStyle(.plain)
                        .help(choice.label)
                        .accessibilityLabel("\(choice.label) accent")
                        .accessibilityAddTraits(model.accentChoice == choice ? .isSelected : [])
                    }
                }
            }
        }
    }

    // MARK: - Spotify Form

    private var spotifySettingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Spotify API Credentials")
                        .font(.headline)
                    Text("Optional: public playlists load without keys, but credentials are faster and also provide track lengths and cover art.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusBadge(isConfigured: AppSecretsLoader.isSpotifyConfigured())
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Client ID")
                    .font(.callout.weight(.medium))
                TextField("Paste Spotify Client ID", text: $spotifyClientId)
                    .textFieldStyle(.roundedBorder)

                Text("Client Secret")
                    .font(.callout.weight(.medium))
                HStack {
                    if showSpotifySecret {
                        TextField("Paste Spotify Client Secret", text: $spotifyClientSecret)
                            .textFieldStyle(.roundedBorder)
                    } else {
                        SecureField("Paste Spotify Client Secret", text: $spotifyClientSecret)
                            .textFieldStyle(.roundedBorder)
                    }
                    Button {
                        showSpotifySecret.toggle()
                    } label: {
                        Image(systemName: showSpotifySecret ? "eye.slash" : "eye")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }

                // Redirect URI helper
                VStack(alignment: .leading, spacing: 4) {
                    Text("Redirect URI (Spotify requires 127.0.0.1 instead of localhost):")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        Text("http://127.0.0.1:8888/callback")
                            .font(.system(.caption, design: .monospaced))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .textSelection(.enabled)

                        Button {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString("http://127.0.0.1:8888/callback", forType: .string)
                            redirectUriCopied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                                redirectUriCopied = false
                            }
                        } label: {
                            Label(redirectUriCopied ? "Copied" : "Copy URI", systemImage: redirectUriCopied ? "checkmark" : "doc.on.doc")
                        }
                        .controlSize(.small)
                    }
                }
                .padding(.top, 4)
            }

            HStack(spacing: 12) {
                Button("Save Credentials") {
                    AppSecretsLoader.saveSpotify(clientId: spotifyClientId, clientSecret: spotifyClientSecret)
                    model.refreshConfiguredSources()
                    spotifyStatus = "Spotify credentials saved successfully!"
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(spotifyClientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          spotifyClientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    spotifyTesting = true
                    spotifyTestResult = nil
                    let id = spotifyClientId
                    let secret = spotifyClientSecret
                    Task {
                        let error = await model.testSpotifyConnection(clientId: id, clientSecret: secret)
                        spotifyTestOK = (error == nil)
                        spotifyTestResult = error ?? "Connected — these credentials work."
                        spotifyTesting = false
                    }
                } label: {
                    if spotifyTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Test Connection", systemImage: "bolt.horizontal")
                    }
                }
                .controlSize(.small)
                .disabled(spotifyTesting)

                if AppSecretsLoader.isSpotifyConfigured() {
                    Button("Clear", role: .destructive) {
                        AppSecretsLoader.clearSpotify()
                        spotifyClientId = ""
                        spotifyClientSecret = ""
                        model.refreshConfiguredSources()
                        spotifyStatus = "Cleared Spotify credentials."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if !spotifyStatus.isEmpty {
                Text(spotifyStatus)
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            if let result = spotifyTestResult {
                Label(result, systemImage: spotifyTestOK ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(spotifyTestOK ? Color.green : Color.red)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("How to get credentials:")
                    .font(.caption.weight(.semibold))
                Text("1. Visit the Spotify Developer Dashboard.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("2. Create an App (Select Web API, enter App Name and paste the Redirect URI above).")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("3. Copy your Client ID and Client Secret here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("Open Spotify Developer Dashboard ↗", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                    .font(.caption)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - Apple Music Form

    private var appleMusicSettingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Apple MusicKit Configuration")
                        .font(.headline)
                    Text("Required for fetching Apple Music catalog playlists.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusBadge(isConfigured: AppSecretsLoader.isAppleMusicConfigured())
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Team ID")
                    .font(.callout.weight(.medium))
                TextField("e.g. 10-character Apple Developer Team ID", text: $appleTeamId)
                    .textFieldStyle(.roundedBorder)

                Text("Key ID")
                    .font(.callout.weight(.medium))
                TextField("e.g. 10-character MusicKit Key ID", text: $appleKeyId)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Text("MusicKit Private Key (.p8)")
                        .font(.callout.weight(.medium))
                    Spacer()
                    Button("Browse .p8 File…") {
                        pickP8File()
                    }
                    .font(.caption)
                }

                TextEditor(text: $applePrivateKeyPEM)
                    .font(.system(.caption, design: .monospaced))
                    .frame(height: 90)
                    .padding(4)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                    )
            }

            HStack(spacing: 12) {
                Button("Save Credentials") {
                    AppSecretsLoader.saveAppleMusic(
                        teamId: appleTeamId,
                        keyId: appleKeyId,
                        privateKeyPEM: applePrivateKeyPEM
                    )
                    model.refreshConfiguredSources()
                    appleStatus = "Apple Music credentials saved successfully!"
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(appleTeamId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          appleKeyId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                          applePrivateKeyPEM.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    appleTesting = true
                    appleTestResult = nil
                    let team = appleTeamId
                    let key = appleKeyId
                    let pem = applePrivateKeyPEM
                    Task {
                        let error = await model.testAppleMusicConnection(teamId: team, keyId: key, privateKeyPEM: pem)
                        appleTestOK = (error == nil)
                        appleTestResult = error ?? "Connected — this key works."
                        appleTesting = false
                    }
                } label: {
                    if appleTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Test Connection", systemImage: "bolt.horizontal")
                    }
                }
                .controlSize(.small)
                .disabled(appleTesting)

                if AppSecretsLoader.isAppleMusicConfigured() {
                    Button("Clear", role: .destructive) {
                        AppSecretsLoader.clearAppleMusic()
                        appleTeamId = ""
                        appleKeyId = ""
                        applePrivateKeyPEM = ""
                        model.refreshConfiguredSources()
                        appleStatus = "Cleared Apple Music credentials."
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }

            if !appleStatus.isEmpty {
                Text(appleStatus)
                    .font(.caption)
                    .foregroundStyle(.green)
            }

            if let result = appleTestResult {
                Label(result, systemImage: appleTestOK ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(appleTestOK ? Color.green : Color.red)
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("How to get credentials:")
                    .font(.caption.weight(.semibold))
                Text("1. Sign in to developer.apple.com/account.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("2. Create a MusicKit Key and download the .p8 file.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("3. Note your Team ID (top right of developer account) and Key ID.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Link("Apple Developer MusicKit documentation ↗", destination: URL(string: "https://developer.apple.com/documentation/musickit")!)
                    .font(.caption)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - SoundCloud Form

    private var soundCloudSettingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("SoundCloud Integration")
                        .font(.headline)
                    Text("Ready to use out-of-the-box with zero configuration required.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                statusBadge(isConfigured: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill")
                        .font(.title2)
                        .foregroundStyle(.orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("SoundCloud is active and fully supported")
                            .font(.callout.weight(.medium))
                        Text("No API keys, developer accounts, or secret tokens are needed.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.orange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.orange.opacity(0.25), lineWidth: 1)
                )
            }

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Supported link types:")
                    .font(.caption.weight(.semibold))
                Text("• Playlist / Sets: https://soundcloud.com/artist/sets/playlist-name")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("• Single Tracks: https://soundcloud.com/artist/track-name")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                Text("• Mobile Share Links: https://on.soundcloud.com/...")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    // MARK: - General Section

    private var generalSettingsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            // Header card with app info
            HStack(spacing: 12) {
                if let iconURL = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png") ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png"),
                   let nsImg = NSImage(contentsOf: iconURL) {
                    Image(nsImage: nsImg)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 44, height: 44)
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text("dubyu.rip")
                        .font(.title3.weight(.bold))
                    HStack(spacing: 6) {
                        Text("Version \(updater.currentVersion)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)

                        Text("GitHub Release")
                            .font(.caption2)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(Capsule())
                    }
                }

                Spacer()
            }
            .padding(12)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            // Fun Download Stats Counter
            HStack(spacing: 12) {
                Image(systemName: "flame.fill")
                    .font(.title2)
                    .foregroundStyle(.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Total Tracks Downloaded")
                        .font(.callout.weight(.semibold))
                    Text("\(model.totalTracksDownloaded) track\(model.totalTracksDownloaded == 1 ? "" : "s") downloaded of all-time on this Mac 🎉")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(12)
            .background(Color.orange.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.orange.opacity(0.25), lineWidth: 1)
            )

            // Update status & actions
            VStack(alignment: .leading, spacing: 12) {
                switch updater.status {
                case .idle:
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Check for updates to ensure you have the latest features, improvements, and fixes.")
                            .font(.callout)
                            .foregroundStyle(.secondary)

                        Button {
                            updater.checkForUpdates()
                        } label: {
                            Label("Check for Updates", systemImage: "arrow.triangle.2.circlepath")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                case .checking:
                    HStack(spacing: 10) {
                        ProgressView()
                            .scaleEffect(0.8)
                        Text("Checking GitHub for the latest release…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)

                case .upToDate(let version):
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("dubyu.rip is up to date (v\(version))")
                                .font(.headline)
                                .foregroundStyle(.green)
                        }

                        if let lastChecked = updater.lastCheckedDate {
                            Text("Last checked: \(lastChecked.formatted(date: .abbreviated, time: .shortened))")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                        Button("Check Again") {
                            updater.checkForUpdates()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                case .updateAvailable(let release):
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 6) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundStyle(.blue)
                            Text("New version available: \(release.tagName)")
                                .font(.headline)
                                .foregroundStyle(.blue)
                        }

                        if let name = release.name, !name.isEmpty {
                            Text(name)
                                .font(.subheadline.weight(.semibold))
                        }

                        if let body = release.body, !body.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("Release Notes:")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)

                                ScrollView {
                                    Text(body)
                                        .font(.caption)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(8)
                                }
                                .frame(maxHeight: 120)
                                .background(Color(nsColor: .controlBackgroundColor))
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            }
                        }

                        HStack(spacing: 10) {
                            Button {
                                updater.downloadAndInstallUpdate(release: release)
                            } label: {
                                Label("Download & Install Update", systemImage: "arrow.down.app.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)

                            Link("View on GitHub ↗", destination: URL(string: release.htmlUrl)!)
                                .font(.caption)
                        }
                    }

                case .downloading(let progress):
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Downloading update from GitHub…")
                            .font(.callout.weight(.medium))
                        ProgressView(value: progress > 0 ? progress : nil)
                        Text("Extracting and installing new version…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)

                case .readyToRestart(let appPath):
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(.green)
                            Text("Update Installed Successfully!")
                                .font(.headline)
                                .foregroundStyle(.green)
                        }

                        Text("The latest version has been downloaded and installed. Restart the app now to finish updating.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button {
                            updater.relaunch(appPath: appPath)
                        } label: {
                            Label("Restart dubyu.rip Now", systemImage: "arrow.clockwise.circle.fill")
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }

                case .error(let message):
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text("Update Check Failed")
                                .font(.headline)
                                .foregroundStyle(.orange)
                        }

                        Text(message)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        Button("Retry") {
                            updater.checkForUpdates()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Divider()

            HStack {
                Text("Repository: github.com/\(AppUpdateManager.repoOwner)/\(AppUpdateManager.repoName)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Link("Releases ↗", destination: URL(string: "https://github.com/\(AppUpdateManager.repoOwner)/\(AppUpdateManager.repoName)/releases")!)
                    .font(.caption)
            }

            Divider()

            // First Launch Setup Tour
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("First Launch Setup Tour")
                        .font(.callout.weight(.medium))
                    Text("Re-run the step-by-step configuration wizard.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Launch Tour…") {
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                        model.replayOnboarding()
                    }
                }
                .controlSize(.small)
            }

            Divider()

            // Danger zone
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Label("Danger Zone", systemImage: "exclamationmark.triangle.fill")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.red)
                        Text("Reset Application Data clears all configured credentials (Spotify & Apple Music), preferences and history, then restarts the app with the first-launch tour.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 8)
                    if !showResetConfirm {
                        Button("Reset & Relaunch…", role: .destructive) {
                            showResetConfirm = true
                            resetConfirmText = ""
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }

                if showResetConfirm {
                    HStack(spacing: 8) {
                        TextField("Type RESET to confirm", text: $resetConfirmText)
                            .textFieldStyle(.roundedBorder)
                            .frame(maxWidth: 200)
                        Button("Reset & Relaunch", role: .destructive) {
                            model.resetApplicationAndRelaunch()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                        .controlSize(.small)
                        .disabled(resetConfirmText.trimmingCharacters(in: .whitespaces).uppercased() != "RESET")
                        Button("Cancel") {
                            showResetConfirm = false
                            resetConfirmText = ""
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(12)
            .background(Color.red.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .stroke(Color.red.opacity(0.35), lineWidth: 1)
            )
        }
    }

    // MARK: - Activity Log Section

    private var visibleLogLines: [String] {
        model.logLines.filter { line in
            if logErrorsOnly {
                let l = line.lowercased()
                let isProblem = l.contains("error") || l.contains("failed") || l.contains("no confident") || l.contains("[user report]") || l.contains("warning")
                if !isProblem { return false }
            }
            if !logSearch.isEmpty && !line.localizedCaseInsensitiveContains(logSearch) { return false }
            return true
        }
    }

    private var activityLogSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                sectionHeader("Activity Log", "Process output and download diagnostics.")
                Spacer()
                if !model.logLines.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(visibleLogLines.joined(separator: "\n"), forType: .string)
                        logCopied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            logCopied = false
                        }
                    } label: {
                        Label(logCopied ? "Copied" : "Copy", systemImage: logCopied ? "checkmark" : "doc.on.doc")
                    }
                    .controlSize(.small)

                    Button {
                        exportLog()
                    } label: {
                        Label("Export…", systemImage: "square.and.arrow.up")
                    }
                    .controlSize(.small)

                    Button("Clear") {
                        model.clearLog()
                    }
                    .controlSize(.small)
                }
            }

            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Filter log", text: $logSearch)
                        .textFieldStyle(.plain)
                        .font(.callout)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Color.secondary.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: Theme.chipRadius, style: .continuous))

                Toggle("Problems only", isOn: $logErrorsOnly)
                    .toggleStyle(.checkbox)
                    .font(.caption)
            }

            ScrollView {
                Text(visibleLogLines.isEmpty ? "No matching log activity." : visibleLogLines.joined(separator: "\n"))
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 340)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 1)
            )
        }
    }

    private func exportLog() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "dubyu.rip-log.txt"
        panel.canCreateDirectories = true
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let header = "dubyu.rip \(updater.currentVersion) — activity log exported \(Date().formatted())\n\n"
            try? (header + model.logText).write(to: url, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - Helpers

    @ViewBuilder
    private func statusBadge(isConfigured: Bool) -> some View {
        if isConfigured {
            HStack(spacing: 4) {
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Text("Configured")
                    .foregroundStyle(.green)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.green.opacity(0.12))
            .clipShape(Capsule())
        } else {
            HStack(spacing: 4) {
                Image(systemName: "exclamationmark.circle.fill")
                    .foregroundStyle(.orange)
                Text("Not Configured")
                    .foregroundStyle(.orange)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Color.orange.opacity(0.12))
            .clipShape(Capsule())
        }
    }

    private func loadCurrentSecrets() {
        if let creds = try? AppSecretsLoader.spotify() {
            spotifyClientId = creds.clientId
            spotifyClientSecret = creds.clientSecret
        }
        if let creds = try? AppSecretsLoader.appleMusic() {
            appleTeamId = creds.teamId
            appleKeyId = creds.keyId
            applePrivateKeyPEM = creds.privateKeyPEM
        }
    }

    private func pickP8File() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = []
        panel.prompt = "Choose .p8 Key"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            if let contents = try? String(contentsOf: url, encoding: .utf8) {
                applePrivateKeyPEM = contents
            }
        }
    }
}
