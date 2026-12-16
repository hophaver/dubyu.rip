import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var model: AppViewModel
    @Environment(\.dismiss) private var dismiss

    enum Tab: String, CaseIterable, Identifiable {
        case general = "General"
        case sources = "Sources"
        case cobalt = "Cobalt"
        case log = "Log"
        var id: String { rawValue }
    }

    @State private var tab: Tab = .general

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Button("Done") {
                    model.refreshConfiguredSources()
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
            .padding(12)

            Divider()

            Group {
                switch tab {
                case .general: GeneralSettingsView()
                case .sources: SourcesSettingsView()
                case .cobalt: CobaltSettingsView()
                case .log: ActivityLogView(log: model.log)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 540, height: 560)
        .onDisappear { model.refreshConfiguredSources() }
    }
}

/// Small "Configured / Not set" indicator used in section headers.
struct ConfiguredBadge: View {
    let isConfigured: Bool

    var body: some View {
        Label(isConfigured ? "Configured" : "Not set", systemImage: isConfigured ? "checkmark.circle.fill" : "circle.dashed")
            .font(.caption)
            .foregroundStyle(isConfigured ? .green : .secondary)
    }
}

struct SectionTitle: View {
    let title: String
    var configured: Bool?

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            if let configured { ConfiguredBadge(isConfigured: configured) }
        }
    }
}
