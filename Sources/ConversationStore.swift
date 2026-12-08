import Foundation
import Combine

/// Owns the on-device conversations: loads them from the app container on
/// launch, writes each one back as its own JSON file, and performs the
/// secure-overwrite purge that mirrors the Ember desktop app.
@MainActor
final class ConversationStore: ObservableObject {
    @Published private(set) var conversations: [Conversation] = []

    private let dir: URL

    init() {
        let base = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        dir = base.appendingPathComponent("Conversations", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
    }

    private func fileURL(_ id: UUID) -> URL {
        dir.appendingPathComponent("\(id.uuidString).json")
    }

    func load() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return
        }
        let decoder = JSONDecoder()
        var loaded: [Conversation] = []
        for f in files where f.pathExtension == "json" {
            if let data = try? Data(contentsOf: f),
               let c = try? decoder.decode(Conversation.self, from: data) {
                loaded.append(c)
            }
        }
        conversations = loaded.sorted { $0.updatedAt > $1.updatedAt }
    }

    func conversation(_ id: UUID) -> Conversation? {
        conversations.first { $0.id == id }
    }

    @discardableResult
    func newConversation(model: String) -> Conversation {
        let c = Conversation(title: Conversation.defaultTitle, model: model)
        conversations.insert(c, at: 0)
        persist(c)
        return c
    }

    func save(_ conversation: Conversation) {
        var c = conversation
        c.updatedAt = Date()
        if let idx = conversations.firstIndex(where: { $0.id == c.id }) {
            conversations[idx] = c
        } else {
            conversations.insert(c, at: 0)
        }
        persist(c)
        conversations.sort { $0.updatedAt > $1.updatedAt }
    }

    private func persist(_ c: Conversation) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted]
        if let data = try? encoder.encode(c) {
            try? data.write(to: fileURL(c.id), options: .atomic)
        }
    }

    // MARK: - Secure purge

    /// Securely delete a single conversation: overwrite its file before unlink.
    func securePurge(_ id: UUID) {
        secureUnlink(fileURL(id))
        conversations.removeAll { $0.id == id }
    }

    /// Securely delete every conversation (Settings → "Purge all chats").
    func purgeAll() {
        for c in conversations { secureUnlink(fileURL(c.id)) }
        conversations.removeAll()
        // Sweep any stray/orphaned files too.
        if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files where f.pathExtension == "json" { secureUnlink(f) }
        }
    }

    /// Two-pass random overwrite, then remove — the same best-effort scrub the
    /// desktop app's `store.secureUnlink` does. iOS SSD wear-levelling and APFS
    /// snapshots mean this cannot be *guaranteed*; the Settings copy is honest
    /// about that.
    private func secureUnlink(_ url: URL) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return }
        let size = (try? fm.attributesOfItem(atPath: url.path)[.size] as? Int) ?? nil
        if let size, size > 0, let handle = try? FileHandle(forWritingTo: url) {
            let chunkSize = 64 * 1024
            for _ in 0..<2 {
                try? handle.seek(toOffset: 0)
                var remaining = size
                while remaining > 0 {
                    let n = min(chunkSize, remaining)
                    var bytes = [UInt8](repeating: 0, count: n)
                    for i in 0..<n { bytes[i] = UInt8.random(in: 0...255) }
                    try? handle.write(contentsOf: Data(bytes))
                    remaining -= n
                }
                try? handle.synchronize()
            }
            try? handle.close()
        }
        try? fm.removeItem(at: url)
    }
}
