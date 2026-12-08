# Ember

A native iOS chat client for your **own local LLMs** — the mobile companion to
the Ember desktop app. Ember talks to a home-lab Ollama GPU load balancer and
streams replies straight to your iPhone. No cloud, no App Store, no paid Apple
Developer Program: it's built **unsigned** on a GitHub Actions macOS runner and
installed with a **free Apple ID** via AltStore / SideStore.

## What it does

- **Streaming chat** against Ollama's native `/api/chat`, rendered as Markdown
  with scrollable, copyable code blocks.
- **Model picker** populated live from `/api/tags`; per-conversation model.
- **Think toggle** for reasoning models (e.g. `qwen3`) — the thinking trace is
  shown collapsed above each reply.
- **On-device history** — conversations are saved as JSON in the app container;
  nothing leaves the phone except the prompts you send to your own server.
- **Secure Purge** — per-chat (swipe → 🔥) and "Purge all chats" in Settings
  overwrite the conversation file before deleting it, mirroring the desktop app.
- **Configurable endpoint(s)** with automatic fallback, plus optional Cloudflare
  Access service-token headers for off-LAN use.

Scope is deliberately **chat-only**. The desktop app's file/shell/browser agent
tools do not port to iOS's sandbox; `web_fetch` / `web_search` may come later.

## Networking — reaching your server

The in-app **Base URL** defaults to the LAN load balancer:

```
http://192.168.1.210:11434
```

with `http://192.168.1.22:11434` and `http://192.168.1.21:11434` as fallbacks.
On the home Wi-Fi, that just works (iOS will prompt once for **Local Network**
access — allow it). Everything is user-configurable in **Settings → Endpoints**.

Off the home LAN the phone can't see `192.168.1.x`. Two supported options:

### Option A — Tailscale (recommended, simplest)

A native app can't complete Cloudflare Access's one-time-PIN **web** login, so a
VPN-style path is the least-friction choice for a personal app:

1. Put the load-balancer host (or any node that can reach `.210`) on your
   tailnet, and install **Tailscale** on the iPhone.
2. In Ember, set **Base URL** to the Tailscale address, e.g.
   `http://100.x.y.z:11434` or a MagicDNS name like `http://ollama-lb:11434`.

No app changes, end-to-end encrypted, works anywhere Tailscale is up.

### Option B — Cloudflare tunnel + Access **service token**

If you'd rather publish through the existing `*.j-huebner.com` Cloudflare tunnel:

1. Add a public hostname on the **Westpark** tunnel, e.g.
   `ollama.j-huebner.com` → `http://192.168.1.210:11434`.
2. Put a **Cloudflare Access** application in front of it, and create a
   **service token** (Access → Service Auth). Add an Access policy that allows
   that service token (an *Include → Service Token* rule).
3. In Ember, set **Base URL** to `https://ollama.j-huebner.com` and paste the
   token's **Client ID** and **Client Secret** under
   **Settings → Cloudflare Access**. Ember sends them as
   `CF-Access-Client-Id` / `CF-Access-Client-Secret` headers, which Access
   accepts without the interactive OTP page.

> The service token is stored in app preferences on the device only and is never
> committed to this repo.

## Install on the iPhone (SideStore)

SideStore re-signs on-device over a local tunnel, so the 7-day renewal doesn't
need a desktop running — the best fit here.

1. One-time: install SideStore and pair it (via AltServer/Jitterbug once).
2. SideStore → **Sources** → **＋** → paste:
   ```
   https://raw.githubusercontent.com/jhueby/ember-mobile/main/altstore-source.json
   ```
3. Open the source → **Ember** → **Install**. Sign in with your free Apple ID
   when prompted (credentials stay on device).
4. Trust it: **Settings → General → VPN & Device Management → [your Apple ID] →
   Trust**. On iOS 16+ you may also need **Developer Mode** on
   (**Settings → Privacy & Security → Developer Mode**), then reboot.
5. Enable SideStore background refresh so it re-signs before 7 days lapse.

**Manual path:** download the `.ipa` from
[Releases](https://github.com/jhueby/ember-mobile/releases) and install it with
Sideloadly or AltStore's *install from file* (no auto-renew — redo weekly).

> **Free Apple ID limits:** signatures expire after **7 days**; at most **3**
> sideloaded apps installed at once; ~10 new App IDs per week (so the bundle id
> `com.jhuebner.ember` is reused across every rebuild).

## Build / release

The Xcode project is generated from `project.yml` via
[XcodeGen](https://github.com/yonaskolb/XcodeGen) on the runner — `*.xcodeproj`
is gitignored, so there's nothing to open or commit on Windows.

- **Release:** `git tag v1.0.0 && git push origin v1.0.0` — the macOS runner
  builds the unsigned `.ipa`, publishes a GitHub Release, and prepends the
  version to `altstore-source.json`. Or run **iOS Release (unsigned IPA)**
  manually with a version input.
- **CI:** every push runs a signing-disabled compile gate.

Bump the tag for updates (`v1.1.0`); keep the same bundle id so SideStore treats
it as an update, not a new app.

_Not affiliated with Apple. Sideload apps you trust, onto devices you own._
