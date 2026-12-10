# IPTVnator (iOS)

**IPTVnator for iOS** is an experimental platform build. It runs the
**IPTVnator browser app** inside a native WKWebView, served by a loopback HTTP
server embedded in the app (the iOS counterpart of the
[Android / Fire TV shell](../tv-shell/README.md)).

```
IPA
├── WKWebView ◄── http://127.0.0.1:43330/   (loopback server, Network.framework)
│                   ├── /              IPTVnator PWA (App/www, the Angular bundle)
│                   └── /api/*         404 — no embedded backend yet, see below
└── external links open in Safari
```

IPTVnator is a player: it does not provide channels, playlists or subscriptions.

## What works, what is missing

Works like the PWA in Safari: M3U playlists (URL or file import), Xtream Codes
accounts, EPG, favorites, watch history, the web players. Data persists between
launches because the shell serves a fixed port, so the WebView origin — and its
IndexedDB storage — stays stable.

Missing compared with the Android shell:

- **No embedded provider backend.** The Android shell ships a Java port of
  `apps/web-backend` that proxies M3U/Xtream/Stalker requests and sidesteps
  browser CORS. The iOS shell has no such backend yet, so requests go out of
  the WebView like in a desktop browser: providers must send CORS headers.
  Self-hosting the [IPTVnator web backend](../apps/web-backend/) and connecting
  to it from the app works around strict providers.
- **No remote-control layer.** The PWA's touch and keyboard interfaces apply.
- Stalker portals that require the MAG `User-Agent`/cookie pair are not
  reachable from the WebView.

## Build the IPA (CI, unsigned)

Run the **Build iOS shell (IPA)** workflow (it also builds the Android/Fire TV
APK in the same run). It produces an **unsigned** `iptvnator-ios-shell-*.ipa`
artifact. Without a paid Apple Developer account, install it by re-signing with
a free Apple ID using [Sideloadly](https://sideloadly.io) or AltStore, valid
for 7 days per free signing. With a paid account, sign with Xcode instead (below).

## Build and sign locally (macOS)

```bash
# 1. the PWA, from the repository root
pnpm install --frozen-lockfile --ignore-scripts
pnpm nx build web --configuration=pwa
# 2. copy it into the shell
ios-shell/scripts/bundle-pwa.sh dist/apps/web
# 3. generate and open the Xcode project (brew install xcodegen)
cd ios-shell && xcodegen generate && open iptvnator-ios.xcodeproj
# 4. in Xcode: Signing & Capabilities → select your team → run on a device
```

## Trademark

If you redistribute a modified build outside the project, apply
[`TRADEMARK.md`](../TRADEMARK.md) (distinct name and icon).
