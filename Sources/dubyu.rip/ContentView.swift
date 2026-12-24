import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        ZStack {
            // Translucent window background (vibrancy).
            VisualEffectBackground()
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: Theme.sectionSpacing) {
                HeaderBar()

                if let drive = model.detectedRemovableDrive {
                    BannerRow(
                        systemImage: "externaldrive.badge.plus",
                        tint: .blue,
                        title: "Removable drive detected: **\(drive.name)**",
                        detail: "Use it as your download destination?",
                        primaryTitle: "Use Drive",
                        primaryAction: { model.acceptRemovableDrive(drive) },
                        dismissAction: { model.dismissRemovableDrive() }
                    )
                }

                if let link = model.clipboardLink, model.tracks.isEmpty {
                    BannerRow(
                        systemImage: "doc.on.clipboard",
                        tint: .accentColor,
                        title: "Playlist link found on your clipboard",
                        detail: link,
                        primaryTitle: "Load",
                        primaryAction: { model.loadClipboardLink() },
                        dismissAction: { model.dismissClipboardLink() }
                    )
                }

                SetupCard()

                if let info = model.playlistInfo, !model.tracks.isEmpty {
                    PlaylistHeaderCard(info: info)
                }

                DownloadBar()

                TrackListSection()

                FooterBar()
            }
            .padding(Theme.pagePadding)
            .animation(.easeInOut(duration: 0.2), value: model.tracks.isEmpty)
        }
        .frame(minWidth: 520, idealWidth: 560, minHeight: 600, idealHeight: 720)
        .background(WindowConfigurator())
        .tint(model.accentChoice.color)
        .preferredColorScheme(model.appearanceChoice.colorScheme)
        .onDrop(of: [.url, .plainText], isTargeted: $model.isDropTargeted) { providers in
            model.handleDrop(providers: providers)
        }
        .onAppear {
            model.refreshConfiguredSources()
            model.updateTrackFileURLs()
            model.checkClipboardForLink()
        }
        .alert("Duplicate Tracks Found", isPresented: $model.showDuplicateAlert) {
            Button("Download New Only") {
                model.confirmDuplicateDownload()
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            if let info = model.duplicateWarning {
                Text("Found \(info.duplicateCount) existing track(s) in \(model.destinationFolderDisplayName) out of \(info.totalCount) tracks.\n\nExisting files will be skipped automatically to avoid duplicates. Would you like to proceed?")
            }
        }
        .sheet(isPresented: $model.showSettings) {
            SettingsView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showAudioConverter) {
            AudioConverterView()
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showOnboarding) {
            OnboardingView()
                .environmentObject(model)
        }
        .sheet(item: $model.matchPickerTrack) { track in
            MatchPickerView(track: track)
                .environmentObject(model)
        }
        .sheet(item: $model.downloadSummary) { summary in
            DownloadSummarySheet(summary: summary)
                .environmentObject(model)
        }
    }
}
