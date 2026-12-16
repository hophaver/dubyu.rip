import SwiftUI

struct GeneralSettingsView: View {
    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var updater = AppUpdateManager.shared
    @State private var showResetAlert = false

    var body: some View {
        Form {
            Section("Library") {
                LabeledContent("Folder") {
                    HStack {
                        Text(model.destinationPath.isEmpty ? "Not set" : model.destinationPath)
                            .lineLimit(1)
                            .truncationMode(.head)
                            .foregroundStyle(.secondary)
                        Button("Choose…") { model.pickDestinationFolder() }
                    }
                }
                Picker("Format", selection: $model.format) {
                    ForEach(AudioFormat.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Downloaded", value: "\(model.totalTracksDownloaded) tracks")
            }

            Section("Updates") {
                LabeledContent("Version", value: updater.currentVersion)
                UpdateStatusRow(updater: updater)
            }

            Section("App") {
                LabeledContent("Setup tour") {
                    Button("Run…") {
                        dismiss()
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { model.replayOnboarding() }
                    }
                }
                LabeledContent("Reset all data") {
                    Button("Reset & Relaunch…", role: .destructive) { showResetAlert = true }
                }
                Link("github.com/\(AppUpdateManager.repoOwner)/\(AppUpdateManager.repoName)",
                     destination: URL(string: "https://github.com/\(AppUpdateManager.repoOwner)/\(AppUpdateManager.repoName)")!)
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
        .alert("Reset dubyu.rip?", isPresented: $showResetAlert) {
            Button("Reset & Relaunch", role: .destructive) { model.resetApplicationAndRelaunch() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Deletes credentials, preferences and history, then relaunches with the setup tour.")
        }
    }
}

private struct UpdateStatusRow: View {
    @ObservedObject var updater: AppUpdateManager

    var body: some View {
        switch updater.status {
        case .idle:
            LabeledContent("Status") {
                Button("Check for Updates") { updater.checkForUpdates() }
            }
        case .checking:
            LabeledContent("Status") { ProgressView().controlSize(.small) }
        case .upToDate(let v):
            LabeledContent("Status") {
                HStack {
                    Text("Up to date (\(v))").foregroundStyle(.secondary)
                    Button("Check") { updater.checkForUpdates() }
                }
            }
        case .updateAvailable(let release):
            LabeledContent("Available: \(release.tagName)") {
                HStack {
                    Link("Notes", destination: URL(string: release.htmlUrl)!)
                    Button("Install") { updater.downloadAndInstallUpdate(release: release) }
                        .buttonStyle(.borderedProminent)
                }
            }
        case .downloading(let p):
            LabeledContent("Installing") {
                ProgressView(value: p > 0 ? p : nil).frame(width: 140)
            }
        case .readyToRestart(let path):
            LabeledContent("Installed") {
                Button("Restart") { updater.relaunch(appPath: path) }
                    .buttonStyle(.borderedProminent)
            }
        case .error(let message):
            LabeledContent("Update failed") {
                HStack {
                    Text(message).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    Button("Retry") { updater.checkForUpdates() }
                }
            }
        }
    }
}
