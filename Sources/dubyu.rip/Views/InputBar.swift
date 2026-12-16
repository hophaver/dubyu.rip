import SwiftUI

/// One input for everything: playlist links, DJ set / mix links, or a pasted tracklist.
struct InputBar: View {
    @EnvironmentObject private var model: AppViewModel
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: model.inputKind.systemImage)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(kindColor)
                        .frame(width: 16, height: 18)
                    TextField("Playlist, DJ set or tracklist", text: $model.input, axis: .vertical)
                        .textFieldStyle(.plain)
                        .lineLimit(1...6)
                        .focused($focused)
                        .onSubmit { model.loadPlaylist() }
                    if !model.input.isEmpty {
                        Button { model.clearInput() } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .help("Clear")
                    }
                }
                .padding(.horizontal, 9)
                .padding(.vertical, 7)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(focused ? Color.accentColor.opacity(0.6) : Color(nsColor: .separatorColor), lineWidth: 1))

                Button { model.pasteFromClipboard() } label: {
                    Image(systemName: "doc.on.clipboard")
                }
                .controlSize(.large)
                .help("Paste and load")
                .disabled(model.isLoadingPlaylist)

                Button {
                    focused = false
                    model.loadPlaylist()
                } label: {
                    Text("Load").frame(minWidth: 44)
                }
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!model.canLoad || model.isDownloading)
            }

            if model.inputKind != .empty || model.pasteAlertMessage != nil {
                HStack(spacing: 6) {
                    if let msg = model.pasteAlertMessage {
                        Text(msg).foregroundStyle(.orange)
                    } else {
                        Text(model.inputKind.label).foregroundStyle(kindColor)
                        if case .tracklist = model.inputKind {
                            Text("\(TracklistParser.entries(fromPastedText: model.input).count) tracks")
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .font(.caption.weight(.medium))
                .padding(.leading, 4)
            }
        }
    }

    private var kindColor: Color {
        switch model.inputKind {
        case .empty: return .secondary
        case .invalid: return .orange
        default: return .accentColor
        }
    }
}

struct OptionsBar: View {
    @EnvironmentObject private var model: AppViewModel

    var body: some View {
        HStack(spacing: 10) {
            Picker("Format", selection: $model.format) {
                ForEach(AudioFormat.allCases) { Text($0.label).tag($0) }
            }
            .labelsHidden()
            .fixedSize()
            .disabled(model.isDownloading)

            Button { model.pickDestinationFolder() } label: {
                Label(model.destinationFolderDisplayName, systemImage: "folder")
                    .lineLimit(1)
            }
            .help(model.destinationPath.isEmpty ? "Choose download folder" : model.destinationPath)
            .disabled(model.isDownloading)

            if model.destinationURL != nil {
                Button { model.revealDestinationFolder() } label: { Image(systemName: "arrow.up.forward.square") }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
            }
            Spacer()
        }
        .controlSize(.small)
    }
}
