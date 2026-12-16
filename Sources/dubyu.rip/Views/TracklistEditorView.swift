import SwiftUI

/// Plain-text tracklist editor. One track per line: `[time] Artist - Title`.
struct TracklistEditorView: View {
    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    private var parsedCount: Int { TracklistParser.entries(fromPastedText: text).count }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("Tracklist").font(.headline)
                Text("one per line · 0:00 Artist - Title")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                Spacer()
                Text("\(parsedCount) tracks")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            TextEditor(text: $text)
                .font(.system(.callout, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor)))

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Apply") { model.applyTracklist(text) }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(parsedCount == 0)
            }
        }
        .padding(16)
        .frame(width: 560, height: 480)
        .onAppear { text = model.tracklistDraft }
    }
}
