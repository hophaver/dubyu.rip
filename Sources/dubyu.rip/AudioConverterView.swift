import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AudioConverterView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var model: AppViewModel

    @State private var inputFiles: [ConverterFileItem] = []
    @State private var targetFormat: ConverterAudioFormat = .mp3
    @State private var outputDirectoryPath: String = ""
    @State private var isConverting = false
    @State private var fileStatuses: [UUID: ConversionStatus] = [:]
    @State private var completedCount = 0
    @State private var statusMessage = ""
    @State private var isTargetedForDrop = false

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 14) {
                // Header
                HStack(alignment: .center) {
                    HStack(spacing: 9) {
                        Image(systemName: "arrow.triangle.2.circlepath.circle.fill")
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(.tint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Audio Converter")
                                .font(.title3.weight(.bold))
                            Text("Convert any audio or video files to high-quality audio formats.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }

                    Spacer()

                    Button("Close") {
                        dismiss()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                // Dual-Column Main Content Card
                HStack(spacing: 14) {
                    // Left Column: Source Input Files & Folders
                    leftSourceColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                    // Right Column: Destination Location & Target Format
                    rightOutputColumn
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                .frame(maxHeight: .infinity)

                // Footer with Status
                HStack(alignment: .center) {
                    if !statusMessage.isEmpty {
                        Text(statusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()

                    if !outputDirectoryPath.isEmpty && completedCount > 0 {
                        Button {
                            revealOutputFolder()
                        } label: {
                            Label("Open Output Folder", systemImage: "folder")
                        }
                        .controlSize(.small)
                    }
                }
            }
            .padding(18)
        }
        .frame(width: 720, height: 560)
        .onAppear {
            if outputDirectoryPath.isEmpty {
                outputDirectoryPath = model.destinationPath.isEmpty
                    ? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music").path
                    : model.destinationPath
            }
        }
    }

    // MARK: - Left Column: Source Files

    private var leftSourceColumn: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Source Files")
                    .font(.headline)
                if !inputFiles.isEmpty {
                    Text("\(inputFiles.count)")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(Capsule())
                }
                Spacer()
                if !inputFiles.isEmpty && !isConverting {
                    Button("Clear All") {
                        inputFiles.removeAll()
                        fileStatuses.removeAll()
                        completedCount = 0
                        statusMessage = ""
                    }
                    .buttonStyle(.plain)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }

            // Drop zone / file list
            ZStack {
                RoundedRectangle(cornerRadius: 8)
                    .fill(Color(nsColor: .textBackgroundColor))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .stroke(
                                isTargetedForDrop ? Color.blue : Color(nsColor: .separatorColor).opacity(0.6),
                                lineWidth: isTargetedForDrop ? 2 : 1
                            )
                    )

                if inputFiles.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.down.doc.fill")
                            .font(.system(size: 32))
                            .foregroundStyle(isTargetedForDrop ? Color.blue : Color.secondary.opacity(0.6))

                        Text("Drop audio/video files or folders here")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)

                        HStack(spacing: 8) {
                            Button("Select Files…") {
                                pickFiles()
                            }
                            .controlSize(.small)

                            Button("Select Folder…") {
                                pickFolder()
                            }
                            .controlSize(.small)
                        }
                    }
                    .padding(16)
                } else {
                    VStack(spacing: 0) {
                        List {
                            ForEach(inputFiles) { item in
                                HStack(spacing: 8) {
                                    Image(systemName: "music.note")
                                        .foregroundStyle(.secondary)
                                        .font(.caption)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.filename)
                                            .font(.body.weight(.medium))
                                            .lineLimit(1)
                                        Text("\(item.inputExtension) • \(item.fileSizeString)")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    // Status
                                    statusIndicator(for: item.id)

                                    if !isConverting {
                                        Button {
                                            inputFiles.removeAll { $0.id == item.id }
                                            fileStatuses.removeValue(forKey: item.id)
                                        } label: {
                                            Image(systemName: "xmark.circle")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.vertical, 2)
                            }
                        }
                        .listStyle(.plain)

                        // Quick Add Buttons Bar
                        HStack {
                            Button("Add More…") {
                                pickFiles()
                            }
                            .controlSize(.small)
                            .disabled(isConverting)

                            Spacer()
                        }
                        .padding(8)
                        .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
                    }
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isTargetedForDrop) { providers in
                handleDrop(providers: providers)
                return true
            }
        }
    }

    // MARK: - Right Column: Target Settings & Actions

    private var rightOutputColumn: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Target Settings")
                .font(.headline)

            VStack(alignment: .leading, spacing: 12) {
                // Destination Location
                VStack(alignment: .leading, spacing: 6) {
                    Text("Destination Location:")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Text(outputDirectoryDisplayName)
                            .font(.callout.weight(.semibold))
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(Color(nsColor: .controlBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))

                        Button("Choose…") {
                            pickOutputDirectory()
                        }
                        .controlSize(.small)
                        .disabled(isConverting)
                    }
                }

                Divider()

                // Target Format
                VStack(alignment: .leading, spacing: 8) {
                    Text("Convert to Format:")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)

                    ForEach(ConverterAudioFormat.allCases) { f in
                        HStack {
                            Image(systemName: targetFormat == f ? "largecircle.fill.circle" : "circle")
                                .foregroundStyle(targetFormat == f ? Color.blue : Color.secondary)
                            Text(f.displayName)
                                .font(.callout.weight(targetFormat == f ? .semibold : .regular))
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(targetFormat == f ? Color.blue.opacity(0.12) : Color.clear)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            if !isConverting {
                                targetFormat = f
                            }
                        }
                    }
                }

                Spacer()

                // Progress Bar (during conversion)
                if isConverting || completedCount > 0 {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Progress:")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(completedCount) / \(inputFiles.count)")
                                .font(.caption.monospacedDigit().weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        ProgressView(value: Double(completedCount), total: Double(max(1, inputFiles.count)))
                    }
                }

                // Action Button
                Button {
                    startConversion()
                } label: {
                    HStack {
                        Spacer()
                        Image(systemName: "arrow.triangle.2.circlepath")
                        Text(isConverting ? "Converting…" : "Convert \(inputFiles.count) File\(inputFiles.count == 1 ? "" : "s")")
                            .font(.body.weight(.semibold))
                        Spacer()
                    }
                    .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(inputFiles.isEmpty || isConverting || outputDirectoryPath.isEmpty)
            }
            .padding(14)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
            )
        }
    }

    // MARK: - Helpers & Drop Handlers

    private var outputDirectoryDisplayName: String {
        let trimmed = outputDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return "No folder selected" }
        return URL(fileURLWithPath: trimmed).path
    }

    @ViewBuilder
    private func statusIndicator(for id: UUID) -> some View {
        switch fileStatuses[id] {
        case .converting:
            ProgressView()
                .scaleEffect(0.6)
        case .completed:
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(.green)
                .font(.caption)
        case .failed:
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundStyle(.red)
                .font(.caption)
        case .pending, .none:
            EmptyView()
        }
    }

    private func handleDrop(providers: [NSItemProvider]) {
        for provider in providers {
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                guard let data = item as? Data,
                      let url = URL(dataRepresentation: data, relativeTo: nil) else { return }
                DispatchQueue.main.async {
                    let collected = AudioConverterService.collectSupportedFiles(from: [url])
                    for f in collected {
                        if !inputFiles.contains(where: { $0.url == f.url }) {
                            inputFiles.append(f)
                        }
                    }
                }
            }
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            .audio, .movie, .video,
            UTType(filenameExtension: "mp3")!,
            UTType(filenameExtension: "flac")!,
            UTType(filenameExtension: "m4a")!,
            UTType(filenameExtension: "opus")!,
            UTType(filenameExtension: "wav")!
        ]
        panel.prompt = "Select"
        panel.begin { response in
            guard response == .OK else { return }
            let collected = AudioConverterService.collectSupportedFiles(from: panel.urls)
            for f in collected {
                if !inputFiles.contains(where: { $0.url == f.url }) {
                    inputFiles.append(f)
                }
            }
        }
    }

    private func pickFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select Folder"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            let collected = AudioConverterService.collectSupportedFiles(from: [url])
            for f in collected {
                if !inputFiles.contains(where: { $0.url == f.url }) {
                    inputFiles.append(f)
                }
            }
        }
    }

    private func pickOutputDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Select"
        if !outputDirectoryPath.isEmpty {
            panel.directoryURL = URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
        }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            outputDirectoryPath = url.path
        }
    }

    private func revealOutputFolder() {
        let trimmed = outputDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let url = URL(fileURLWithPath: trimmed, isDirectory: true)
        NSWorkspace.shared.selectFile(nil, inFileViewerRootedAtPath: url.path)
    }

    private func startConversion() {
        guard !isConverting, !inputFiles.isEmpty, !outputDirectoryPath.isEmpty else { return }
        let outputDir = URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
        let format = targetFormat
        let items = inputFiles

        isConverting = true
        completedCount = 0
        statusMessage = "Converting files…"

        for item in items {
            fileStatuses[item.id] = .pending
        }

        Task {
            let service = AudioConverterService.shared
            for item in items {
                fileStatuses[item.id] = .converting(progress: 0.1)
                do {
                    let outURL = try await service.convert(
                        file: item,
                        to: format,
                        outputDirectory: outputDir,
                        onProgress: { p in
                            Task { @MainActor in
                                self.fileStatuses[item.id] = .converting(progress: p)
                            }
                        }
                    )
                    fileStatuses[item.id] = .completed(outputURL: outURL)
                } catch {
                    fileStatuses[item.id] = .failed(error: error.localizedDescription)
                }
                completedCount += 1
            }
            statusMessage = "Conversion finished: \(completedCount) / \(items.count) files."
            isConverting = false
        }
    }
}
