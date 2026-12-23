# Marv Browser

A calm, Dia-inspired mobile and tablet browser for **Android**, **iPhone**, and **iPad** built with **Flutter** and `flutter_inappwebview`.

## Phase 1 Highlights

- **Dia Calm Craft Visual System** — Dynamic website `theme-color` tinting blended into the browser chrome and active tabs, frosted translucent pills, warm neutral light/dark canvases, and crisp micro-interactions.
- **Purpose-Built Phone Chrome (`< 768dp`)** — Thumb-friendly floating bottom pill bar that collapses into a slim domain chip while scrolling, swipe left/right on the pill to switch tabs, pull up for the visual Tab Grid, and edge-swipe back/forward navigation.
- **Purpose-Built iPad & Tablet Chrome (`>= 768dp`)** — Dia-style top tab strip with active-tab color tinting, unified command/address bar, collapsible left sidebar (`⌘\`), **in-app Split View** (`⌘⇧S`) running two live tabs side-by-side without reloading WebViews, and full hardware keyboard shortcuts (`⌘L`, `⌘T`, `⌘W`, `⌘⇧T`, `⌘R`, `⌘[`, `⌘]`, `⌘F`, `⌘1–9`, `⌘+/⌘-/⌘0`).
- **Spaces & Private Space** — Switch between themed Spaces (Personal, Work, custom Spaces) with Pinned Favorites and optional tab auto-archive, plus a dedicated Private Space with ephemeral incognito sessions, app-switcher privacy blur, and optional Face ID / Touch ID / Fingerprint lock.
- **Omnibar, Google Default & Search Bangs** — Intent-first Start Page, always-on Google live search suggestions, local history/bookmark/open-tab autocomplete, custom search engines, and built-in `!bangs` (`!g`, `!yt`, `!w`, `!r`, `!gh`, `!ddg`, `!maps`, `!mdn`, `!k`).
- **Marv Shield (Ad & Tracker Blocker)** — Native iOS `WKContentRuleList` rules + fast Android `shouldInterceptRequest` domain matcher & cosmetic CSS hiding with a per-site Shield toggle.
- **Daily-Driver Suite** — Downloads Manager, Find in Page, Request Desktop Site, per-domain Text Zoom, Bookmarks with folders, Reading List, grouped-by-day History, Android Default Browser intent support, and local-first SQLite with JSON / AES-256-GCM encrypted backup & restore.
- **Phase 2 Marvin AI (Opt-In BYOK)**
  - **BYOK Multi-Provider Engine:** Dormant until you add an API key in **Settings -> Marvin (BYOK)**. Hardware-backed key storage (Android Keystore / iOS Keychain) supporting **Google Gemini** (Gemini Helium / Gemini 4 / 3.8 Flash), **OpenAI**, **Anthropic Claude**, **OpenRouter**, **xAI (Grok)**, **Mistral**, **Groq**, **DeepSeek**, and **Custom / Local Ollama**, with live `/models` discovery and optional Fast vs. Vision/Agent model routing.
  - **Page Vision & Human-Like Interaction:** Pure-Dart Set-of-Mark numbered viewport screenshots + Shadow-DOM interactive element map + framework-safe DOM actions + Android native `MotionEvent` tap fallback, subtle on-page click ripples, live glowing agent indicator, approval gates for sensitive actions, and automatic handoff on logins/CAPTCHAs.
  - **Multi-Tab Quick-Read & Dia Parity:** 3-tier Quick-Read cache reading all open tabs (hot + hibernated) in parallel, tab switching & Split View orchestration, `@tab` / `@All Tabs` mentions, built-in & custom `/skills` (`/summarize`, `/compare`, `/brief`, `/extract`, `/explain`, `/draft`, `/act`), Unified AI + Search Omnibar, text-selection `"Ask Marvin"` chip, local Memory notes, iPad right-hand Side Panel (`⌘E`), and 3-detent Marvin Phone sheet with interactive drag handle.

## Local Development (Windows / Android)

```bash
flutter pub get
flutter analyze
flutter test
flutter run
```

## iOS & iPadOS Cloud CI

Every push to `main` runs `.github/workflows/ci_ios.yml` on `macos-latest` to verify CocoaPods resolution and unsigned iOS/iPadOS Xcode builds (`Marv-unsigned.ipa`), alongside `.github/workflows/ci_android.yml` for analysis, tests, and Android APK builds.
