<p align="left">
  <img src="assets/icon/marv_logo.png" alt="Marv Browser Logo" width="76" style="border-radius: 18px;" />
</p>

# Marv Browser

A calm, Dia-inspired mobile and tablet AI browser for **Android**, **iPhone**, and **iPad** built with **Flutter** (`material_ui`) and `flutter_inappwebview`.

## Download

Get the latest prebuilt installers directly from [GitHub Releases](https://github.com/LasseHartmann/Marv/releases/latest):

- **Android (Release APK, API 24+):** [Download `Marv-android.apk`](https://github.com/LasseHartmann/Marv/releases/latest/download/Marv-android.apk)
  - Download on your Android device and tap to install.
- **iPhone (Dedicated Unsigned IPA, iOS 15+ — exact Android phone UI):** [Download `Marv-iphone-unsigned.ipa`](https://github.com/LasseHartmann/Marv/releases/latest/download/Marv-iphone-unsigned.ipa)
  - Sideload with [AltStore](https://altstore.io/), [SideStore](https://sidestore.io/), [Sideloadly](https://sideloadly.io/), or Xcode.
- **iPad (Dedicated Unsigned IPA, iPadOS 15+ — Split View & Safari minimizable bar):** [Download `Marv-ipad-unsigned.ipa`](https://github.com/LasseHartmann/Marv/releases/latest/download/Marv-ipad-unsigned.ipa)
  - Sideload with [AltStore](https://altstore.io/), [SideStore](https://sidestore.io/), [Sideloadly](https://sideloadly.io/), or Xcode.

> To cut a new release, push a version tag (e.g. `git tag v1.1.0 && git push origin v1.1.0`) or trigger **Release (Android APK, iPhone IPA & iPad IPA)** from the **Actions** tab.

## Highlights

- **Dia Calm Craft Visual System** — Dynamic website `theme-color` and bottom-edge color tinting blended into the browser chrome and active tabs, warm neutral light/dark canvases, and crisp micro-interactions.
- **Purpose-Built Phone Chrome (`< 768dp`)** — Zero-overlap docked bottom pill tray tinted to the page's bottom color, pull-only collapse/expand (never moves on scroll), horizontal tab swipe preserving collapsed state, interactive 1:1 pull-up morph into an Arc-style overlapping **Window Deck** (swipe up to close with Undo), and edge-swipe back/forward navigation.
- **Zero-Reload Multitasking** — Structurally invariant viewport tree, stable-order hot WebView stack backed by native `InAppWebViewKeepAlive` tokens (up to 8 live web tabs on phones / 12 on tablets, excluding blank Start Pages), one-shot scroll restore with thumbnail fade-in when waking hibernated tabs, renderer crash recovery, and OS memory-pressure trimming.
- **Purpose-Built iPad & Tablet Chrome (`>= 768dp`)** — Dia-style top tab strip with active-tab color tinting, unified command/address bar, collapsible left sidebar (`⌘\`), **in-app Split View** (`⌘⇧S`) running two live tabs side-by-side without reloading WebViews, and full hardware keyboard shortcuts (`⌘L`, `⌘T`, `⌘W`, `⌘⇧T`, `⌘R`, `⌘[`, `⌘]`, `⌘F`, `⌘1–9`, `⌘+/⌘-/⌘0`).
- **Tab Groups & Private Mode** — Editable Tab Groups (`Main` + custom groups) with Pinned Favorites and optional tab auto-archive, plus a dedicated Private Space (in Quick Menu & Settings) with ephemeral incognito sessions, app-switcher privacy curtain, and optional Face ID / Touch ID / Fingerprint lock.
- **Omnibar, Google Default & Search Bangs** — Intent-first Start Page, always-on Google live search suggestions, local history/bookmark/open-tab autocomplete, custom search engines, and built-in `!bangs` (`!g`, `!yt`, `!w`, `!r`, `!gh`, `!ddg`, `!maps`, `!mdn`, `!k`).
- **Marv Shield (Ad & Tracker Blocker)** — Native iOS `WKContentRuleList` rules + fast Android `shouldInterceptRequest` domain matcher & cosmetic CSS hiding with a per-site Shield toggle.
- **Daily-Driver Suite** — Downloads Manager, Find in Page, Request Desktop Site, per-domain Text Zoom, Bookmarks with folders, Reading List, grouped-by-day History, Android Default Browser intent support, and local-first SQLite with JSON / AES-256-GCM encrypted backup & restore.
- **Marvin AI (Opt-In BYOK)**
  - **BYOK Multi-Provider Engine:** Dormant until you add an API key in **Settings -> Marvin (BYOK)**. Hardware-backed key storage (Android Keystore / iOS Keychain) supporting **Google Gemini** (Gemini Helium / Gemini 4 / 3.8 Flash), **OpenAI**, **Anthropic Claude**, **OpenRouter**, **xAI (Grok)**, **Mistral**, **Groq**, **DeepSeek**, and **Custom / Local Ollama**, with live `/models` discovery and optional Fast vs. Vision/Agent model routing.
  - **Page Vision & Human-Like Interaction:** Pure-Dart Set-of-Mark numbered viewport screenshots + Shadow-DOM interactive element map + framework-safe DOM actions + Android native `MotionEvent` tap fallback, subtle on-page click ripples, live glowing agent indicator, approval gates for sensitive actions, and automatic handoff on logins/CAPTCHAs.
  - **Multi-Tab Quick-Read & Dia Parity:** 3-tier Quick-Read cache reading all open tabs (hot + hibernated) in parallel, tab switching & Split View orchestration, `@tab` / `@All Tabs` mentions, built-in & custom `/skills` (`/summarize`, `/compare`, `/brief`, `/extract`, `/explain`, `/draft`, `/act`), Unified AI + Search Omnibar, text-selection `"Ask Marvin"` chip, local Memory notes, iPad right-hand Side Panel (`⌘E`), and 3-detent Marvin Phone sheet with interactive drag handle.

## Local Development

Requires Flutter `3.47+` (`3.50.4` tested) and Dart `3.13+`.

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

## CI & Automated Releases

- `.github/workflows/ci_android.yml` — Runs `flutter analyze`, `flutter test`, and debug APK builds on every push/PR to `main`.
- `.github/workflows/ci_ios.yml` — Runs `flutter analyze` and unsigned iOS/iPadOS Xcode builds (`Marv-unsigned.ipa`) on `macos-latest`.
- `.github/workflows/release.yml` — Triggered on `v*` tags or manually via **Actions -> Release**; builds `Marv-android.apk`, `Marv-ios-unsigned.ipa`, and `SHA256SUMS.txt` and publishes them to [GitHub Releases](https://github.com/LasseHartmann/Marv/releases).
