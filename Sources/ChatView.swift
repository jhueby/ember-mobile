import SwiftUI
import UIKit

struct ChatView: View {
    let conversationID: UUID

    @EnvironmentObject var store: ConversationStore
    @EnvironmentObject var settings: AppSettings

    @State private var conversation = Conversation(title: Conversation.defaultTitle, model: "")
    @State private var loaded = false

    @State private var input = ""
    @State private var models: [OllamaModel] = []
    @State private var isStreaming = false
    @State private var streamTask: Task<Void, Never>?
    @State private var errorText: String?
    @State private var backend: String?

    var body: some View {
        VStack(spacing: 0) {
            messagesList
            if let errorText {
                errorBanner(errorText)
            }
            inputBar
        }
        .navigationTitle(conversation.title.isEmpty ? Conversation.defaultTitle : conversation.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) { modelMenu }
        }
        .onAppear(perform: loadOnce)
        .onDisappear { persist() }
    }

    // MARK: Messages

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(conversation.messages) { message in
                        MessageBubble(message: message)
                            .id(message.id)
                    }
                    if let backend, isStreaming {
                        Text("via \(backend)")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .id("backend")
                    }
                }
                .padding()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: conversation.messages.last?.content) { _ in
                scrollToBottom(proxy)
            }
            .onChange(of: conversation.messages.count) { _ in
                scrollToBottom(proxy)
            }
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        guard let last = conversation.messages.last else { return }
        withAnimation(.easeOut(duration: 0.15)) {
            proxy.scrollTo(last.id, anchor: .bottom)
        }
    }

    // MARK: Input bar

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Message \(conversation.model)…", text: $input, axis: .vertical)
                .lineLimit(1...6)
                .textFieldStyle(.plain)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color(.secondarySystemBackground))
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            if isStreaming {
                Button(action: stop) {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(.secondary)
                }
            } else {
                Button(action: send) {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .foregroundStyle(canSend ? Color.accentColor : Color.secondary)
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var canSend: Bool {
        !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !conversation.model.isEmpty
    }

    private func errorBanner(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(Color.red.opacity(0.85))
    }

    // MARK: Model menu + Think toggle

    private var modelMenu: some View {
        Menu {
            if models.isEmpty {
                Text("No models loaded")
            }
            Picker("Model", selection: $conversation.model) {
                ForEach(models) { m in
                    Text(m.name).tag(m.name)
                }
                if !models.contains(where: { $0.name == conversation.model }) && !conversation.model.isEmpty {
                    Text(conversation.model).tag(conversation.model)
                }
            }
            Divider()
            Toggle(isOn: $settings.think) {
                Label("Think (reasoning)", systemImage: "brain")
            }
            Button {
                Task { await loadModels() }
            } label: {
                Label("Reload models", systemImage: "arrow.clockwise")
            }
        } label: {
            HStack(spacing: 4) {
                if settings.think {
                    Image(systemName: "brain").font(.caption2)
                }
                Text(conversation.model.isEmpty ? "Model" : conversation.model)
                    .lineLimit(1)
                Image(systemName: "chevron.down").font(.caption2)
            }
            .font(.subheadline)
        }
    }

    // MARK: Lifecycle

    private func loadOnce() {
        guard !loaded else { return }
        loaded = true
        if let existing = store.conversation(conversationID) {
            conversation = existing
        } else {
            conversation.id = conversationID
        }
        if conversation.model.isEmpty {
            conversation.model = settings.defaultModel
        }
        Task { await loadModels() }
    }

    private func loadModels() async {
        let client = OllamaClient(config: settings.config)
        if let fetched = try? await client.fetchModels() {
            models = fetched
            if conversation.model.isEmpty, let first = fetched.first {
                conversation.model = first.name
            }
        }
    }

    private func persist() {
        guard loaded, !conversation.messages.isEmpty else { return }
        store.save(conversation)
    }

    // MARK: Send / stop

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !isStreaming else { return }
        input = ""
        errorText = nil
        backend = nil

        conversation.messages.append(ChatMessage(role: .user, content: text))
        if conversation.title == Conversation.defaultTitle || conversation.title.isEmpty {
            conversation.title = String(text.prefix(42))
        }

        let assistant = ChatMessage(role: .assistant, content: "", isStreaming: true)
        let assistantID = assistant.id
        conversation.messages.append(assistant)
        store.save(conversation)

        let outbound = conversation.messages.filter { $0.id != assistantID }
        let model = conversation.model
        let client = OllamaClient(config: settings.config)
        isStreaming = true

        streamTask = Task { @MainActor in
            do {
                for try await delta in client.streamChat(model: model, messages: outbound) {
                    if let b = delta.backend { backend = b }
                    if let idx = conversation.messages.firstIndex(where: { $0.id == assistantID }) {
                        conversation.messages[idx].content += delta.content
                        conversation.messages[idx].thinking += delta.thinking
                    }
                    if delta.done { break }
                }
            } catch is CancellationError {
                // user stopped — keep whatever streamed in
            } catch {
                errorText = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
            finishStreaming(assistantID)
        }
    }

    private func stop() {
        streamTask?.cancel()
    }

    private func finishStreaming(_ assistantID: UUID) {
        if let idx = conversation.messages.firstIndex(where: { $0.id == assistantID }) {
            conversation.messages[idx].isStreaming = false
            if conversation.messages[idx].content.isEmpty && conversation.messages[idx].thinking.isEmpty {
                conversation.messages.remove(at: idx)
            }
        }
        isStreaming = false
        streamTask = nil
        store.save(conversation)
    }
}

// MARK: - Message bubble

private struct MessageBubble: View {
    let message: ChatMessage

    var body: some View {
        if message.role == .user {
            HStack {
                Spacer(minLength: 40)
                Text(message.content)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.accentColor.opacity(0.18))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                if !message.thinking.isEmpty {
                    ThinkingView(text: message.thinking)
                }
                if message.content.isEmpty && message.isStreaming {
                    ProgressView()
                        .padding(.vertical, 4)
                } else {
                    MarkdownMessageView(text: message.content)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct ThinkingView: View {
    let text: String
    @State private var expanded = false

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 4)
        } label: {
            Label("Thinking", systemImage: "brain")
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(10)
        .background(Color(.secondarySystemBackground).opacity(0.6))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}
