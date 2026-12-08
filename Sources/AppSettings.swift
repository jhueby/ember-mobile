import Foundation
import Combine

/// User-configurable settings, backed by `UserDefaults`. Published so SwiftUI
/// views update, and written through on every change.
final class AppSettings: ObservableObject {
    private let d = UserDefaults.standard

    /// Primary endpoint. Defaults to the home-lab Ollama GPU load balancer on
    /// the LAN. Override for Tailscale / a Cloudflare-tunneled hostname.
    @Published var baseURL: String { didSet { d.set(baseURL, forKey: "baseURL") } }

    /// Comma-separated fallbacks, tried in order if the primary is unreachable.
    @Published var fallbackURLs: String { didSet { d.set(fallbackURLs, forKey: "fallbackURLs") } }

    @Published var defaultModel: String { didSet { d.set(defaultModel, forKey: "defaultModel") } }
    @Published var numCtx: Int { didSet { d.set(numCtx, forKey: "numCtx") } }

    /// Ask reasoning models (e.g. qwen3) to emit a thinking trace.
    @Published var think: Bool { didSet { d.set(think, forKey: "think") } }

    /// Optional Cloudflare Access service-token credentials. When set, sent as
    /// CF-Access-Client-Id / CF-Access-Client-Secret headers so the app can
    /// reach an endpoint published behind CF Access without the OTP web login.
    @Published var cfClientId: String { didSet { d.set(cfClientId, forKey: "cfClientId") } }
    @Published var cfClientSecret: String { didSet { d.set(cfClientSecret, forKey: "cfClientSecret") } }

    init() {
        baseURL = d.string(forKey: "baseURL") ?? "http://192.168.1.210:11434"
        fallbackURLs = d.string(forKey: "fallbackURLs")
            ?? "http://192.168.1.22:11434,http://192.168.1.21:11434"
        defaultModel = d.string(forKey: "defaultModel") ?? "qwen3:14b"
        let ctx = d.integer(forKey: "numCtx")
        numCtx = ctx == 0 ? 8192 : ctx
        think = d.bool(forKey: "think")
        cfClientId = d.string(forKey: "cfClientId") ?? ""
        cfClientSecret = d.string(forKey: "cfClientSecret") ?? ""
    }

    /// An immutable, Sendable snapshot safe to hand to the networking layer off
    /// the main actor.
    var config: OllamaConfig {
        var urls: [URL] = []
        if let u = URL(string: baseURL.trimmingCharacters(in: .whitespacesAndNewlines)), !baseURL.isEmpty {
            urls.append(u)
        }
        for part in fallbackURLs.split(separator: ",") {
            let s = part.trimmingCharacters(in: .whitespacesAndNewlines)
            if let u = URL(string: s), !s.isEmpty, !urls.contains(u) { urls.append(u) }
        }
        return OllamaConfig(
            endpoints: urls,
            cfClientId: cfClientId.trimmingCharacters(in: .whitespacesAndNewlines),
            cfClientSecret: cfClientSecret.trimmingCharacters(in: .whitespacesAndNewlines),
            numCtx: numCtx,
            think: think
        )
    }
}
