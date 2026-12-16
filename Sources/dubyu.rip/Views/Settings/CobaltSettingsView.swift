import SwiftUI

/// cobalt is a fallback / alternate downloader. Opt-in: needs your own instance (or one you have a key for).
struct CobaltSettingsView: View {
    @EnvironmentObject private var model: AppViewModel
    @State private var draft = CobaltSettings.empty
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        Form {
            Section {
                TextField("Instance URL", text: $draft.instanceURL, prompt: Text("https://cobalt.example.com"))
                Picker("Auth", selection: $draft.authScheme) {
                    ForEach(CobaltSettings.AuthScheme.allCases) { Text($0.rawValue).tag($0) }
                }
                SecureField("Key / token", text: $draft.apiKey, prompt: Text("optional"))
                HStack {
                    if let testResult {
                        Text(testResult).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    Spacer()
                    if testing { ProgressView().controlSize(.small) }
                    Button("Test") { test() }
                        .disabled(!draft.isConfigured || testing)
                    Button("Save") {
                        model.cobalt = draft
                        testResult = draft.isConfigured ? "Saved." : "Disabled."
                    }
                    .disabled(draft == model.cobalt)
                }
            } header: {
                SectionTitle(title: "Instance", configured: model.cobalt.isConfigured)
            } footer: {
                Text("Used when yt-dlp fails, and for links yt-dlp can’t read. api.cobalt.tools needs a browser Turnstile session, so use your own instance.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("Links") {
                Link("Self-host guide", destination: URL(string: "https://github.com/imputnet/cobalt/blob/main/docs/run-an-instance.md")!)
                Link("API reference", destination: URL(string: "https://github.com/imputnet/cobalt/blob/main/docs/api.md")!)
            }
        }
        .formStyle(.grouped)
        .onAppear { draft = model.cobalt }
    }

    private func test() {
        testing = true
        testResult = nil
        let client = CobaltClient(settings: draft)
        Task {
            do {
                let info = try await client.info()
                testResult = "cobalt \(info.version) · \(info.services.count) services"
            } catch {
                testResult = AppViewModel.describe(error)
            }
            testing = false
        }
    }
}
