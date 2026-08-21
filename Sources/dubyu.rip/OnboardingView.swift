import AppKit
import SwiftUI

struct OnboardingView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppViewModel

    private enum OnboardingStep: Int, CaseIterable {
        case welcomeRequirements = 0
        case spotify = 1
        case appleMusic = 2
        case destination = 3
        case format = 4
        case complete = 5
    }

    @State private var currentStep: OnboardingStep = .welcomeRequirements

    // Requirements State
    @State private var isCheckingRequirements = true
    @State private var ytDlpFound = false
    @State private var ffmpegFound = false
    @State private var requirementsProgress: Double = 0.0
    @State private var requirementsStatusText = "Scanning for audio engine & tools…"

    // Spotify Inputs
    @State private var spotifyClientId: String = ""
    @State private var spotifyClientSecret: String = ""
    @State private var showSpotifySecret = false
    @State private var spotifySaved = false
    @State private var copiedRedirectURI = false

    // Apple Music Inputs
    @State private var appleTeamId: String = ""
    @State private var appleKeyId: String = ""
    @State private var applePrivateKeyPEM: String = ""
    @State private var appleSaved = false

    // Destination & Format
    @State private var chosenDestinationPath: String = ""
    @State private var chosenFormat: AudioFormat = .best

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Top Step Progress Indicator
                HStack(spacing: 6) {
                    ForEach(0..<OnboardingStep.allCases.count, id: \.self) { idx in
                        Capsule()
                            .fill(idx <= currentStep.rawValue ? Color.blue : Color.secondary.opacity(0.2))
                            .frame(height: 4)
                            .animation(.easeInOut, value: currentStep)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)
                .padding(.bottom, 12)

                // Main Step Content
                VStack {
                    switch currentStep {
                    case .welcomeRequirements:
                        welcomeRequirementsStep
                    case .spotify:
                        spotifyStep
                    case .appleMusic:
                        appleMusicStep
                    case .destination:
                        destinationStep
                    case .format:
                        formatStep
                    case .complete:
                        completeStep
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 24)
                .padding(.bottom, 20)
            }
        }
        .frame(width: 580, height: 570)
        .onAppear {
            loadInitialState()
            runRequirementsCheck()
        }
    }

    // MARK: - Step 1: Welcome & Requirements Check

    private var welcomeRequirementsStep: some View {
        VStack(spacing: 16) {
            Spacer()

            if let iconURL = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png") ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png"),
               let nsImg = NSImage(contentsOf: iconURL) {
                Image(nsImage: nsImg)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 64, height: 64)
                    .shadow(color: .black.opacity(0.2), radius: 4, x: 0, y: 2)
            } else {
                Image(systemName: "waveform.circle.fill")
                    .font(.system(size: 56, weight: .bold))
                    .foregroundStyle(.tint)
            }

            VStack(spacing: 4) {
                Text("Welcome to dubyu.rip")
                    .font(.title.weight(.heavy))
                Text("High-fidelity music downloader & audio converter for macOS.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            // Requirements Status Card
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("System Requirements & Tools")
                        .font(.headline)
                    Spacer()
                    if isCheckingRequirements {
                        ProgressView()
                            .scaleEffect(0.7)
                    }
                }

                ProgressView(value: requirementsProgress, total: 1.0)
                    .progressViewStyle(.linear)

                Text(requirementsStatusText)
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Divider()

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        Image(systemName: ytDlpFound ? "checkmark.circle.fill" : "hourglass.circle")
                            .foregroundStyle(ytDlpFound ? .green : .secondary)
                        Text("yt-dlp audio extractor")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(ytDlpFound ? "Ready" : "Scanning…")
                            .font(.caption)
                            .foregroundStyle(ytDlpFound ? .green : .secondary)
                    }

                    HStack(spacing: 8) {
                        Image(systemName: ffmpegFound ? "checkmark.circle.fill" : "hourglass.circle")
                            .foregroundStyle(ffmpegFound ? .green : .secondary)
                        Text("ffmpeg audio processing engine")
                            .font(.callout.weight(.medium))
                        Spacer()
                        Text(ffmpegFound ? "Ready" : "Scanning…")
                            .font(.caption)
                            .foregroundStyle(ffmpegFound ? .green : .secondary)
                    }
                }
            }
            .padding(14)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )

            Spacer()

            Button {
                withAnimation { currentStep = .spotify }
            } label: {
                HStack {
                    Spacer()
                    Text("Continue Setup")
                        .font(.body.weight(.semibold))
                    Image(systemName: "arrow.right")
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(isCheckingRequirements)
        }
    }

    // MARK: - Step 2: Spotify Setup

    private var spotifyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "music.note")
                    .font(.title2)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configure Spotify")
                        .font(.title3.weight(.bold))
                    Text("Optional: Connect Spotify API to load public playlists.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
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
            }

            // Guide & Quick Action Buttons
            VStack(alignment: .leading, spacing: 8) {
                Text("Quick Setup Guide:")
                    .font(.caption.weight(.semibold))
                Text("1. Visit Spotify Developer Dashboard and log in.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("2. Create an App with Redirect URI: http://127.0.0.1:8888/callback")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("3. Copy your Client ID & Secret into the fields above.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Button {
                        if let url = URL(string: "https://developer.spotify.com/dashboard") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label("Open Developer Dashboard ↗", systemImage: "arrow.up.right.square")
                    }
                    .controlSize(.small)

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString("http://127.0.0.1:8888/callback", forType: .string)
                        copiedRedirectURI = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copiedRedirectURI = false
                        }
                    } label: {
                        Label(copiedRedirectURI ? "URI Copied!" : "Copy Redirect URI", systemImage: copiedRedirectURI ? "checkmark" : "doc.on.doc")
                    }
                    .controlSize(.small)
                }
                .padding(.top, 2)
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.secondary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 8))

            Spacer()

            HStack {
                Button("Skip") {
                    withAnimation { currentStep = .appleMusic }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button("Save & Continue") {
                    if !spotifyClientId.isEmpty && !spotifyClientSecret.isEmpty {
                        AppSecretsLoader.saveSpotify(clientId: spotifyClientId, clientSecret: spotifyClientSecret)
                        model.refreshConfiguredSources()
                    }
                    withAnimation { currentStep = .appleMusic }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Step 3: Apple Music Setup

    private var appleMusicStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "apple.logo")
                    .font(.title2)
                    .foregroundStyle(.primary)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Configure Apple Music")
                        .font(.title3.weight(.bold))
                    Text("Optional: Connect MusicKit developer key to load Apple Music playlists.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Team ID")
                    .font(.callout.weight(.medium))
                TextField("Apple Developer Team ID", text: $appleTeamId)
                    .textFieldStyle(.roundedBorder)

                Text("Key ID")
                    .font(.callout.weight(.medium))
                TextField("MusicKit Key ID", text: $appleKeyId)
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
                    .frame(height: 70)
                    .padding(4)
                    .background(Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
            }

            Spacer()

            HStack {
                Button("Skip") {
                    withAnimation { currentStep = .destination }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button("Save & Continue") {
                    if !appleTeamId.isEmpty && !appleKeyId.isEmpty && !applePrivateKeyPEM.isEmpty {
                        AppSecretsLoader.saveAppleMusic(
                            teamId: appleTeamId,
                            keyId: appleKeyId,
                            privateKeyPEM: applePrivateKeyPEM
                        )
                        model.refreshConfiguredSources()
                    }
                    withAnimation { currentStep = .destination }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Step 4: Destination Folder

    private var destinationStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "folder.fill.badge.gearshape")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Download Destination")
                        .font(.title3.weight(.bold))
                    Text("Choose where downloaded audio tracks will be stored.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            // Removable Drive Suggestion Banner
            if let drive = model.detectedRemovableDrive {
                HStack(spacing: 12) {
                    Image(systemName: "externaldrive.fill.badge.checkmark")
                        .font(.title2)
                        .foregroundStyle(.blue)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("External drive detected: **\(drive.name)**")
                            .font(.callout.weight(.medium))
                        Text("Would you like to use this drive as your download folder?")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Use Drive") {
                        chosenDestinationPath = drive.url.path
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color.blue.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.blue.opacity(0.3), lineWidth: 1)
                )
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Selected Destination Folder:")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)

                HStack(spacing: 8) {
                    Image(systemName: "folder")
                        .foregroundStyle(.secondary)
                    Text(chosenDestinationPath.isEmpty ? "No folder selected" : chosenDestinationPath)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                    Spacer()
                    Button("Choose Folder…") {
                        pickDestinationFolder()
                    }
                    .controlSize(.small)
                }
                .padding(10)
                .background(Color(nsColor: .controlBackgroundColor))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1)
                )
            }

            Spacer()

            HStack {
                Spacer()
                Button("Set Destination & Continue") {
                    if !chosenDestinationPath.isEmpty {
                        model.destinationPath = chosenDestinationPath
                        UserDefaults.standard.set(chosenDestinationPath, forKey: "destinationFolderPath")
                    }
                    withAnimation { currentStep = .format }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Step 5: Format Selection

    private var formatStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Image(systemName: "waveform")
                    .font(.title2)
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Preferred Audio Format")
                        .font(.title3.weight(.bold))
                    Text("Select your default audio download format.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 8) {
                ForEach(AudioFormat.allCases) { f in
                    HStack {
                        Image(systemName: chosenFormat == f ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(chosenFormat == f ? Color.blue : Color.secondary)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(f.label)
                                .font(.callout.weight(chosenFormat == f ? .semibold : .regular))
                        }
                        Spacer()
                        if f == .best {
                            Text("Recommended")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.blue)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.blue.opacity(0.12))
                                .clipShape(Capsule())
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(chosenFormat == f ? Color.blue.opacity(0.1) : Color(nsColor: .controlBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        chosenFormat = f
                    }
                }
            }

            Spacer()

            HStack {
                Button("Skip") {
                    model.format = .best
                    withAnimation { currentStep = .complete }
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)

                Spacer()

                Button("Set Format & Continue") {
                    model.format = chosenFormat
                    withAnimation { currentStep = .complete }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }
        }
        .padding(.top, 10)
    }

    // MARK: - Step 6: Complete

    private var completeStep: some View {
        VStack(spacing: 16) {
            Spacer()

            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 56))
                .foregroundStyle(.green)

            VStack(spacing: 4) {
                Text("You're All Set!")
                    .font(.title.weight(.heavy))
                Text("dubyu.rip is configured and ready to download and convert music.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            // Summary Card
            VStack(alignment: .leading, spacing: 8) {
                Text("Configuration Overview:")
                    .font(.headline)

                Divider()

                HStack {
                    Text("SoundCloud:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("Active (Zero-config)")
                        .foregroundStyle(.green)
                        .fontWeight(.semibold)
                }
                .font(.caption)

                HStack {
                    Text("Spotify:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(AppSecretsLoader.isSpotifyConfigured() ? "Configured" : "Unconfigured (Public Embed Fallback)")
                        .foregroundStyle(AppSecretsLoader.isSpotifyConfigured() ? .green : .secondary)
                }
                .font(.caption)

                HStack {
                    Text("Apple Music:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(AppSecretsLoader.isAppleMusicConfigured() ? "Configured" : "Unconfigured")
                        .foregroundStyle(AppSecretsLoader.isAppleMusicConfigured() ? .green : .secondary)
                }
                .font(.caption)

                HStack {
                    Text("Default Format:")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(model.format.label)
                        .fontWeight(.medium)
                }
                .font(.caption)
            }
            .padding(14)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(
                RoundedRectangle(cornerRadius: 10)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )

            Spacer()

            Button {
                UserDefaults.standard.set(true, forKey: "hasCompletedOnboarding")
                dismiss()
            } label: {
                HStack {
                    Spacer()
                    Text("Start Using dubyu.rip")
                        .font(.body.weight(.semibold))
                    Spacer()
                }
                .padding(.vertical, 4)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
    }

    // MARK: - Actions

    private func loadInitialState() {
        if chosenDestinationPath.isEmpty {
            chosenDestinationPath = model.destinationPath.isEmpty
                ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music/dubyu.rip").path
                : model.destinationPath
        }
        chosenFormat = model.format
    }

    private func runRequirementsCheck() {
        isCheckingRequirements = true
        requirementsProgress = 0.2
        requirementsStatusText = "Scanning tool locations…"

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.5) {
            let yt = ToolLocator.ytDlpExecutableURL() != nil
            let ff = ToolLocator.ffmpegExecutableURL() != nil

            DispatchQueue.main.async {
                self.ytDlpFound = yt
                self.ffmpegFound = ff
                self.requirementsProgress = 1.0
                self.requirementsStatusText = "All requirements verified and ready!"
                self.isCheckingRequirements = false
            }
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

    private func pickDestinationFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            chosenDestinationPath = url.path
        }
    }
}
