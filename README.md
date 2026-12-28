# Lumière for iPhone

The iPhone and iPad version of [Lumière](https://github.com/Adefender/Lumiere): its web UI, with a native player and Stremio's streaming
server inside the app. **An early test version.**

An unofficial fan project: not made, endorsed or supported by Stremio. It comes without add-ons or content.
There are also apps for [Android TV and Android phones](https://github.com/Adefender/Lumiere-AndroidTV).

## Install

You need iOS 16 or newer. The app isn't in the App Store; [AltStore](https://faq.altstore.io), [SideStore](https://sidestore.io) or Sideloadly
installs `Lumiere.ipa` with your own Apple ID. With a free one it has to be refreshed every 7 days.

On first start the app downloads Stremio's streaming server (4 MB) from Stremio.

In the player: tap for the controls, double tap a side to seek 10 s or the middle to pause, slide up or down for brightness (left)
and volume (right), hold for 2x. The fullscreen button turns between landscape and portrait.

## Report a problem

Shake the phone anywhere in the app to share its log. It leaves out the addresses of streams and add-ons, as those can contain keys,
but have a look at it before you post it publicly.

## What it's made of

- **UI**: Lumière's web app at the commit in `web-commit`, served inside the phone by `nodejs-project/main.js` and shown in a transparent
  WKWebView. `nodejs-project/ios-shell.js` makes it believe that it runs in Stremio's desktop shell.
- **Player**: [mpv](https://mpv.io) through [MPVKit](https://github.com/mpvkit/MPVKit), under the page.
- **Streaming server**: Stremio's `server.js`, which isn't open source and is downloaded from Stremio, on
  [nodejs-mobile](https://github.com/nodejs-mobile/nodejs-mobile).

## Build

GitHub Actions builds every push: `Lumiere-ipa` is the app, `simulator` has screenshots and the log of a test run.
On a Mac with Xcode, Node.js, pnpm and [XcodeGen](https://github.com/yonaskolb/XcodeGen): `scripts/web.sh`, `scripts/prepare.sh`, then open `Lumiere.xcodeproj`.

License: GPL-3.0
