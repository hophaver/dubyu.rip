import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppViewModel
    @StateObject private var updater = AppUpdateManager.shared

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case general = "General"
        case spotify = "Spotify"
        case appleMusic = "Apple Music"
        case soundCloud = "SoundCloud"
        case activityLog = "Activity Log"

        var id: String { rawValue }
    }

    @State private var selectedTab: SettingsTab = .general
    @State private var showResetAlert = false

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

            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(alignment: .center) {
                    HStack(spacing: 9) {
                        if let iconURL = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png") ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png"),
                           let nsImg = NSImage(contentsOf: iconURL) {
                            Image(nsImage: nsImg)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 24, height: 24)
                        } else {
                            Image(systemName: "waveform.circle.fill")
                                .font(.system(size: 22, weight: .semibold))
                                .foregroundStyle(.tint)
                        }
                        Text("Settings")
                            .font(.title3.weight(.bold))
                    }

                    Spacer()

                    Button("Done") {
                        model.refreshConfiguredSources()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .keyboardShortcut(.defaultAction)
                }

                // Segmented Tab Selector
                Picker("Tab", selection: $selectedTab) {
                    ForEach(SettingsTab.allCases) { tab in
                        Text(tab.rawValue).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                // Detail Content Card
                VStack(alignment: .leading, spacing: 0) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 16) {
                            switch selectedTab {
                            case .general:
                                generalSettingsSection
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
                        .padding(16)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .textBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .overlay(
                    RoundedRectangle(cornerRadius: 10)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                )
            }
            .padding(18)
        }
        .frame(width: 520, height: 580)
        .alert("Reset Application & Settings?", isPresented: $showResetAlert) {
            Button("Reset & Restart", role: .destructive) {
                model.resetApplicationAndRelaunch()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("This will delete all saved Spotify/Apple Music credentials, preferences, and download history, and restart dubyu.rip from scratch with the first-launch setup tour.")
        }
        .onAppear {
            loadCurrentSecrets()
        }
        .onDisappear {
            model.refreshConfiguredSources()
        }
    }

    // MARK: - Spotify Form

    private var spotifySettingsSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Spotify API Credentials")
                        .font(.headline)
                    Text("Required for loading public Spotify playlist tracks.")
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

            // Reset Application Data
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Reset Application Data")
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.red)
                        Text("Clears all configured credentials (Spotify & Apple Music), preferences, and history, and restarts the app with a fresh first-launch onboarding experience.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Reset & Relaunch…", role: .destructive) {
                        showResetAlert = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(10)
            .background(Color.red.opacity(0.05))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.red.opacity(0.2), lineWidth: 1)
            )
        }
    }

    // MARK: - Activity Log Section

    private var activityLogSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Activity Log")
                        .font(.headline)
                    Text("Process output and download diagnostics.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if !model.logText.isEmpty {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(model.logText, forType: .string)
                        logCopied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            logCopied = false
                        }
                    } label: {
                        Label(logCopied ? "Copied" : "Copy Log", systemImage: logCopied ? "checkmark" : "doc.on.doc")
                    }
                    .controlSize(.small)

                    Button("Clear") {
                        model.clearLog()
                    }
                    .controlSize(.small)
                }
            }

            ScrollView {
                Text(model.logText.isEmpty ? "No log activity recorded yet." : model.logText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
                    .textSelection(.enabled)
            }
            .frame(minHeight: 280)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.4), lineWidth: 1)
            )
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
