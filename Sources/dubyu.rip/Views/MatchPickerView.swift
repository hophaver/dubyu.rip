import AppKit
import SwiftUI

/// Lists the search results the matcher considered for a track, with scores and reasons,
/// so the user can preview and pick the right one manually.
struct MatchPickerView: View {
    let track: Track

    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss

    @State private var candidates: [MatchCandidate] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var hideRejected = false

    private var visible: [MatchCandidate] {
        hideRejected ? candidates.filter { !$0.verdict.isRejected } : candidates
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Searching…")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if candidates.isEmpty {
                Text("No results found.")
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List(visible) { candidate in
                    row(candidate)
                        .listRowInsets(EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8))
                }
                .listStyle(.plain)
                .background(Color(nsColor: .textBackgroundColor).opacity(0.85))
                .clipShape(RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.cardRadius, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                )
            }

            HStack {
                Toggle("Hide results the matcher rejected", isOn: $hideRejected)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(18)
        .frame(width: 560, height: 560)
        .task { await load() }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 12) {
            ArtworkView(urlString: track.artworkURL, size: 48, cornerRadius: 8)
            VStack(alignment: .leading, spacing: 2) {
                Text("Choose a match")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(track.title)
                    .font(.headline)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(track.artistName)
                    if let d = track.formattedDuration {
                        Text("·")
                        Text("expected \(d)").monospacedDigit()
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            }
            Spacer()
        }
    }

    // MARK: Rows

    private func row(_ c: MatchCandidate) -> some View {
        let rejected = c.verdict.isRejected
        return VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.raw.title)
                        .font(.callout.weight(.medium))
                        .lineLimit(2)
                    HStack(spacing: 6) {
                        Text(c.raw.channel).lineLimit(1)
                        if let d = c.raw.durationSeconds {
                            Text("·")
                            Text(Formatting.clock(d)).monospacedDigit()
                            if let delta = c.durationDelta {
                                Text(TrackMatcher.signed(delta))
                                    .monospacedDigit()
                                    .foregroundStyle(abs(delta) <= 4 ? Color.green : Color.orange)
                            }
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                Spacer(minLength: 6)
                confidenceBadge(c)
            }

            if let reason = c.verdict.rejectionReason {
                Label(reason, systemImage: "xmark.octagon.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else if !c.reasons.isEmpty {
                Text(c.reasons.prefix(3).joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Button {
                    if let url = URL(string: c.raw.url) { NSWorkspace.shared.open(url) }
                } label: {
                    Label("Preview", systemImage: "play.rectangle")
                }
                .controlSize(.small)

                Button {
                    model.downloadWithCandidate(track, candidate: c)
                    dismiss()
                } label: {
                    Label(rejected ? "Use Anyway" : "Use This", systemImage: "arrow.down.circle")
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(rejected ? Color.gray : Color.accentColor)
            }
        }
        .opacity(rejected ? 0.8 : 1)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func confidenceBadge(_ c: MatchCandidate) -> some View {
        if c.verdict.isRejected {
            Pill(text: "Rejected", color: .orange)
        } else {
            switch c.confidence {
            case .high: Pill(text: "Best match", color: .green, systemImage: "checkmark.seal.fill")
            case .medium: Pill(text: "Likely", color: .blue)
            case .low: Pill(text: "Unsure", color: .secondary)
            }
        }
    }

    // MARK: Loading

    private func load() async {
        isLoading = true
        errorMessage = nil
        do {
            let downloader = try YtDlpDownloader()
            candidates = await downloader.rankedCandidates(
                for: track,
                strictness: model.matchStrictness,
                includeFallbackQueries: true
            )
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? String(describing: error)
        }
        isLoading = false
    }
}

// MARK: - Post-download summary

struct DownloadSummarySheet: View {
    let summary: DownloadSummary

    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: summary.failed.isEmpty ? "checkmark.seal.fill" : "exclamationmark.triangle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(summary.failed.isEmpty ? Color.green : Color.orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.failed.isEmpty ? "All done" : "Finished with some failures")
                        .font(.title3.weight(.bold))
                    Text("Took \(Formatting.humanDuration(summary.elapsed))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack(spacing: 10) {
                stat("\(summary.downloaded)", "downloaded", .green)
                stat("\(summary.skipped)", "already in folder", .secondary)
                stat("\(summary.failed.count)", "failed", summary.failed.isEmpty ? .secondary : .red)
            }

            if !summary.failed.isEmpty {
                Text("Failed tracks")
                    .font(.headline)
                List(summary.failed) { item in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(item.artist) — \(item.title)")
                            .font(.callout.weight(.medium))
                            .lineLimit(1)
                        Text(item.message)
                            .font(.caption)
                            .foregroundStyle(.red)
                            .lineLimit(3)
                    }
                    .padding(.vertical, 2)
                }
                .listStyle(.plain)
                .frame(minHeight: 120, maxHeight: 220)
                .clipShape(RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.controlRadius, style: .continuous)
                        .stroke(Color(nsColor: .separatorColor).opacity(0.6), lineWidth: 1)
                )
            }

            HStack {
                Button {
                    model.revealDestinationFolder()
                } label: {
                    Label("Open Folder", systemImage: "folder")
                }
                Spacer()
                if !summary.failed.isEmpty {
                    Button {
                        dismiss()
                        model.retryFailed()
                    } label: {
                        Label("Retry Failed", systemImage: "arrow.clockwise")
                    }
                }
                Button("Done") { dismiss() }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    private func stat(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.title2.monospacedDigit().weight(.bold))
                .foregroundStyle(color)
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .card()
    }
}
