import Foundation

/// A single chat turn. `thinking` holds reasoning text captured separately from
/// the visible answer (Ollama emits it in `message.thinking` for reasoning
/// models, or inline as <think>…</think>).
struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable {
        case system, user, assistant
    }

    var id: UUID = UUID()
    var role: Role
    var content: String
    var thinking: String = ""
    var date: Date = Date()

    /// Transient — true while the assistant reply is still streaming in.
    /// Not persisted to disk.
    var isStreaming: Bool = false

    init(id: UUID = UUID(),
         role: Role,
         content: String,
         thinking: String = "",
         date: Date = Date(),
         isStreaming: Bool = false) {
        self.id = id
        self.role = role
        self.content = content
        self.thinking = thinking
        self.date = date
        self.isStreaming = isStreaming
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, content, thinking, date
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        role = try c.decode(Role.self, forKey: .role)
        content = try c.decode(String.self, forKey: .content)
        thinking = try c.decodeIfPresent(String.self, forKey: .thinking) ?? ""
        date = try c.decodeIfPresent(Date.self, forKey: .date) ?? Date()
        isStreaming = false
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(role, forKey: .role)
        try c.encode(content, forKey: .content)
        try c.encode(thinking, forKey: .thinking)
        try c.encode(date, forKey: .date)
    }
}

/// An on-device conversation. Persisted as a single JSON file in the app's
/// Application Support container (one file per conversation).
struct Conversation: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var title: String
    var model: String
    var createdAt: Date = Date()
    var updatedAt: Date = Date()
    var messages: [ChatMessage] = []

    static let defaultTitle = "New Chat"

    var preview: String {
        if let last = messages.last(where: { !$0.content.isEmpty }) {
            return last.content.replacingOccurrences(of: "\n", with: " ")
        }
        return "No messages yet"
    }
}
