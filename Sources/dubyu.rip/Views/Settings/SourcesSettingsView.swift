import AppKit
import SwiftUI

struct SourcesSettingsView: View {
    @EnvironmentObject private var model: AppViewModel

    @State private var spotifyClientId = ""
    @State private var spotifyClientSecret = ""
    @State private var appleTeamId = ""
    @State private var appleKeyId = ""
    @State private var applePrivateKeyPEM = ""
    @State private var spotifyConfigured = AppSecretsLoader.isSpotifyConfigured()
    @State private var appleConfigured = AppSecretsLoader.isAppleMusicConfigured()

    private static let redirectURI = "http://127.0.0.1:8888/callback"

    var body: some View {
        Form {
            Section {
                TextField("Client ID", text: $spotifyClientId)
                SecureField("Client Secret", text: $spotifyClientSecret)
                LabeledContent("Redirect URI") {
                    HStack {
                        Text(Self.redirectURI).font(.caption.monospaced()).textSelection(.enabled)
                        Button { copy(Self.redirectURI) } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless)
                    }
                }
                HStack {
                    Link("Developer Dashboard", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                        .font(.caption)
                    Spacer()
                    if spotifyConfigured {
                        Button("Clear", role: .destructive) {
                            AppSecretsLoader.clearSpotify()
                            spotifyClientId = ""; spotifyClientSecret = ""
                            changed()
                        }
                    }
                    Button("Save") {
                        AppSecretsLoader.saveSpotify(clientId: spotifyClientId, clientSecret: spotifyClientSecret)
                        changed()
                    }
                    .disabled(spotifyClientId.isBlank || spotifyClientSecret.isBlank)
                }
            } header: {
                SectionTitle(title: "Spotify", configured: spotifyConfigured)
            }

            Section {
                TextField("Team ID", text: $appleTeamId)
                TextField("Key ID", text: $appleKeyId)
                LabeledContent("Private key (.p8)") {
                    Button(applePrivateKeyPEM.isBlank ? "Choose…" : "Loaded ✓") { pickP8File() }
                }
                HStack {
                    Link("MusicKit docs", destination: URL(string: "https://developer.apple.com/documentation/musickit")!)
                        .font(.caption)
                    Spacer()
                    if appleConfigured {
                        Button("Clear", role: .destructive) {
                            AppSecretsLoader.clearAppleMusic()
                            appleTeamId = ""; appleKeyId = ""; applePrivateKeyPEM = ""
                            changed()
                        }
                    }
                    Button("Save") {
                        AppSecretsLoader.saveAppleMusic(teamId: appleTeamId, keyId: appleKeyId, privateKeyPEM: applePrivateKeyPEM)
                        changed()
                    }
                    .disabled(appleTeamId.isBlank || appleKeyId.isBlank || applePrivateKeyPEM.isBlank)
                }
            } header: {
                SectionTitle(title: "Apple Music", configured: appleConfigured)
            }

            Section {
                LabeledContent("Playlists, tracks, mixes", value: "No setup needed")
            } header: {
                SectionTitle(title: "SoundCloud · YouTube · yt-dlp sites", configured: true)
            }
        }
        .formStyle(.grouped)
        .onAppear(perform: load)
    }

    private func load() {
        if let c = try? AppSecretsLoader.spotify() {
            spotifyClientId = c.clientId
            spotifyClientSecret = c.clientSecret
        }
        if let c = try? AppSecretsLoader.appleMusic() {
            appleTeamId = c.teamId
            appleKeyId = c.keyId
            applePrivateKeyPEM = c.privateKeyPEM
        }
    }

    private func changed() {
        spotifyConfigured = AppSecretsLoader.isSpotifyConfigured()
        appleConfigured = AppSecretsLoader.isAppleMusicConfigured()
        model.refreshConfiguredSources()
    }

    private func copy(_ s: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(s, forType: .string)
    }

    private func pickP8File() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose .p8 Key"
        panel.begin { response in
            guard response == .OK, let url = panel.url,
                  let contents = try? String(contentsOf: url, encoding: .utf8) else { return }
            applePrivateKeyPEM = contents
        }
    }
}

extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
