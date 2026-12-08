import SwiftUI

/// Root screen: the list of saved conversations, with new-chat and settings
/// entry points. Tapping a row pushes the chat view.
struct ContentView: View {
    @EnvironmentObject var store: ConversationStore
    @EnvironmentObject var settings: AppSettings

    @State private var path: [UUID] = []
    @State private var showSettings = false
    @State private var purgeTarget: Conversation?

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if store.conversations.isEmpty {
                    emptyState
                } else {
                    list
                }
            }
            .navigationTitle("Ember")
            .navigationDestination(for: UUID.self) { id in
                ChatView(conversationID: id)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        newChat()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .confirmationDialog(
                "Securely purge this chat?",
                isPresented: Binding(
                    get: { purgeTarget != nil },
                    set: { if !$0 { purgeTarget = nil } }
                ),
                titleVisibility: .visible
            ) {
                Button("Purge", role: .destructive) {
                    if let t = purgeTarget { store.securePurge(t.id) }
                    purgeTarget = nil
                }
                Button("Cancel", role: .cancel) { purgeTarget = nil }
            } message: {
                Text("The conversation file is overwritten before deletion. Content on the server is never stored; the load balancer keeps only in-memory routing data.")
            }
        }
    }

    private var list: some View {
        List {
            ForEach(store.conversations) { convo in
                NavigationLink(value: convo.id) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(convo.title.isEmpty ? Conversation.defaultTitle : convo.title)
                            .font(.headline)
                            .lineLimit(1)
                        Text(convo.preview)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Text("\(convo.model) · \(convo.updatedAt.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                }
                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                    Button(role: .destructive) {
                        purgeTarget = convo
                    } label: {
                        Label("Purge", systemImage: "flame")
                    }
                }
            }
        }
        .listStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "flame")
                .font(.system(size: 52))
                .foregroundStyle(.tint)
            Text("No conversations yet")
                .font(.title3.weight(.semibold))
            Text("Tap the compose button to start chatting with your local models.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button {
                newChat()
            } label: {
                Label("New Chat", systemImage: "square.and.pencil")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(40)
    }

    private func newChat() {
        let convo = store.newConversation(model: settings.defaultModel)
        path.append(convo.id)
    }
}
