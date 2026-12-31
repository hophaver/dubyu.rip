import AppKit
import SwiftUI

struct ContentView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        VStack(spacing: 0) {
            HeaderBar()
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 10)

            VStack(alignment: .leading, spacing: 10) {
                if let drive = model.detectedRemovableDrive {
                    DriveBanner(drive: drive)
                }
                InputBar()
                OptionsBar()
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 12)

            Divider()

            QueueHeader()
                .padding(.horizontal, 16)
                .padding(.vertical, 10)

            QueueView()

            Divider()
            FooterBar()
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
        }
        .frame(minWidth: 680, idealWidth: 760, minHeight: 560, idealHeight: 720)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear { model.refreshConfiguredSources() }
        .sheet(isPresented: $model.showSettings) {
            SettingsView().environmentObject(model)
        }
        .sheet(isPresented: $model.showAudioConverter) {
            AudioConverterView().environmentObject(model)
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView().environmentObject(model)
        }
        .sheet(isPresented: $model.showTracklistEditor) {
            TracklistEditorView().environmentObject(model)
        }
        .sheet(isPresented: $model.showSpotifyImport, onDismiss: { model.spotifyImport.cancel() }) {
            SpotifyImportView(importer: model.spotifyImport)
        }
    }
}

// MARK: - Header

struct HeaderBar: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        HStack(spacing: 10) {
            AppMark(size: 26)
            Text("dubyu.rip")
                .font(.system(size: 17, weight: .heavy, design: .rounded))
            Spacer()
            if model.isLoadingPlaylist {
                ProgressView().controlSize(.small)
            }
            IconButton(systemName: "arrow.triangle.2.circlepath", help: "Convert files") {
                model.showAudioConverter = true
            }
            IconButton(systemName: "gearshape", help: "Settings (⌘,)") {
                model.showSettings = true
            }
        }
        .padding(.leading, 64) // clear the traffic lights in the hidden title bar
    }
}

struct AppMark: View {
    let size: CGFloat
    private static let image: NSImage? = {
        guard let url = Bundle.module.url(forResource: "HeaderIcon", withExtension: "png")
            ?? Bundle.main.url(forResource: "HeaderIcon", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let img = Self.image {
            Image(nsImage: img).resizable().scaledToFit().frame(width: size, height: size)
        } else {
            Image(systemName: "waveform.circle.fill").font(.system(size: size * 0.9)).foregroundStyle(.tint)
        }
    }
}

struct IconButton: View {
    let systemName: String
    let help: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
    }
}

// MARK: - Drive banner

struct DriveBanner: View {
    @EnvironmentObject private var model: AppViewModel
    let drive: RemovableDriveInfo

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "externaldrive.fill").foregroundStyle(.blue)
            Text("Save to **\(drive.name)**?").font(.callout)
            Spacer()
            Button("Use") { model.acceptRemovableDrive(drive) }
                .buttonStyle(.borderedProminent).controlSize(.small)
            Button { model.dismissRemovableDrive() } label: { Image(systemName: "xmark") }
                .buttonStyle(.borderless).controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
    }
}

// MARK: - Footer

struct FooterBar: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        HStack(spacing: 8) {
            Text(model.statusMessage)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text("\(model.totalTracksDownloaded) all-time")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .help("Tracks downloaded on this Mac")
        }
    }
}
