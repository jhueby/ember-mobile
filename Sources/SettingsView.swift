import SwiftUI

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var store: ConversationStore
    @Environment(\.dismiss) private var dismiss

    @State private var models: [OllamaModel] = []
    @State private var testResult: String?
    @State private var testing = false
    @State private var showPurgeAll = false

    var body: some View {
        NavigationStack {
            Form {
                endpointSection
                modelSection
                cloudflareSection
                privacySection
                aboutSection
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task { await loadModels() }
            .confirmationDialog(
                "Purge all chats?",
                isPresented: $showPurgeAll,
                titleVisibility: .visible
            ) {
                Button("Purge everything", role: .destructive) { store.purgeAll() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Every conversation file is overwritten, then deleted. This can't be undone. (SSD wear-levelling means a scrub can't be fully guaranteed on flash storage.)")
            }
        }
    }

    // MARK: Endpoints

    private var endpointSection: some View {
        Section {
            urlField("Base URL", text: $settings.baseURL)
            urlField("Fallback URLs (comma-separated)", text: $settings.fallbackURLs)
            Button {
                Task { await testConnection() }
            } label: {
                HStack {
                    Text("Test connection")
                    if testing { Spacer(); ProgressView() }
                }
            }
            if let testResult {
                Text(testResult)
                    .font(.caption)
                    .foregroundStyle(testResult.hasPrefix("Connected") ? .green : .red)
            }
        } header: {
            Text("Endpoints")
        } footer: {
            Text("Default is the home-lab Ollama load balancer on the LAN. Off-LAN, point this at a Tailscale address or a Cloudflare-tunneled hostname (see below).")
        }
    }

    // MARK: Model

    private var modelSection: some View {
        Section {
            if models.isEmpty {
                TextField("Default model", text: $settings.defaultModel)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            } else {
                Picker("Default model", selection: $settings.defaultModel) {
                    ForEach(models) { m in Text(m.name).tag(m.name) }
                    if !models.contains(where: { $0.name == settings.defaultModel }) {
                        Text(settings.defaultModel).tag(settings.defaultModel)
                    }
                }
            }
            Stepper("Context window: \(settings.numCtx)", value: $settings.numCtx, in: 512...131072, step: 512)
            Toggle("Think (reasoning trace)", isOn: $settings.think)
        } header: {
            Text("Model")
        } footer: {
            Text("\"Think\" asks reasoning models (e.g. qwen3) for a thinking trace, shown collapsed above each reply. Turn it off for models that don't support it.")
        }
    }

    // MARK: Cloudflare Access

    private var cloudflareSection: some View {
        Section {
            TextField("CF-Access-Client-Id", text: $settings.cfClientId)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            SecureField("CF-Access-Client-Secret", text: $settings.cfClientSecret)
        } header: {
            Text("Cloudflare Access (optional)")
        } footer: {
            Text("If your endpoint sits behind Cloudflare Access, create a service token and paste it here. Ember sends it as request headers so it can authenticate without the one-time-PIN web page. Leave blank for LAN or Tailscale.")
        }
    }

    // MARK: Privacy

    private var privacySection: some View {
        Section {
            Button(role: .destructive) {
                showPurgeAll = true
            } label: {
                Label("Purge all chats", systemImage: "flame")
            }
        } header: {
            Text("Privacy")
        } footer: {
            Text("Conversations live only on this device. Ollama (your GPU hosts) stores no prompt content, and the load balancer keeps only in-memory routing metadata. Purge overwrites the local files before deleting them.")
        }
    }

    // MARK: About

    private var aboutSection: some View {
        Section("About") {
            LabeledContent("Version", value: appVersion)
            Link(destination: URL(string: "https://github.com/jhueby/ember-mobile")!) {
                Label("Source on GitHub", systemImage: "link")
            }
        }
    }

    // MARK: Helpers

    private func urlField(_ title: String, text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: text)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .keyboardType(.URL)
                .font(.system(.body, design: .monospaced))
        }
    }

    private var appVersion: String {
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }

    private func loadModels() async {
        let client = OllamaClient(config: settings.config)
        if let fetched = try? await client.fetchModels() { models = fetched }
    }

    private func testConnection() async {
        testing = true
        testResult = nil
        let client = OllamaClient(config: settings.config)
        testResult = await client.test()
        testing = false
        await loadModels()
    }
}
