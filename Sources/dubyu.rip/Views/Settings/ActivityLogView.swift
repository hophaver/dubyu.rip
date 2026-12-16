import AppKit
import SwiftUI

struct ActivityLogView: View {
    @ObservedObject var log: ActivityLog

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text("\(log.lines.count) lines").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(log.text, forType: .string)
                }
                .disabled(log.lines.isEmpty)
                Button("Clear") { log.clear() }
                    .disabled(log.lines.isEmpty)
            }
            .controlSize(.small)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(log.lines.enumerated()), id: \.offset) { i, line in
                            Text(line)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(line.hasPrefix("Failed") || line.hasPrefix("ERROR") ? Color.red : Color.primary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                                .id(i)
                        }
                    }
                    .padding(8)
                }
                .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                .onAppear { proxy.scrollTo(log.lines.count - 1, anchor: .bottom) }
            }
            .overlay {
                if log.lines.isEmpty {
                    Text("No activity yet").font(.callout).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(12)
    }
}
