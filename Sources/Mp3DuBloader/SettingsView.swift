import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppViewModel

    private enum SettingsTab: String, CaseIterable, Identifiable {
        case spotify = "Spotify"
        case appleMusic = "Apple Music"
        case activityLog = "Activity Log"

        var id: String { rawValue }
    }

    @State private var selectedTab: SettingsTab = .spotify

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
                            case .spotify:
                                spotifySettingsSection
                            case .appleMusic:
                                appleMusicSettingsSection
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
