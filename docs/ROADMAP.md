# Roadmap

Scope: Android, iOS and web. Desktop was dropped on 2026-12-03.

## Done (0.1.0)

- Signed content patches with rollback, for Android and iOS
- New-deploy detection and reload, for web
- CLI: keys, patches, web stamp
- Static hosting
- Server: accounts, free packages, API keys, lifetime keys, admin subdomain,
  patch upload and download (not yet deployed)

Checked on 2026-12-03:

| Target | Build | Result |
|---|---|---|
| Android emulator (Pixel 9) | Release | Patch downloaded, applied on next launch |
| iOS Simulator | Debug | Patch downloaded, applied and confirmed |
| Web (built-in browser) | Release | New deploy detected, reload loaded it |

Rollback and tamper rejection are covered by unit tests only.

## Next

0. Choose a licence, and tag releases so users can pin `ref: v0.1.0`.
1. Test on physical Android and iOS devices with a real HTTPS host.
2. Independent security review.
3. Remote UI with [`rfw`](https://pub.dev/packages/rfw), so screens can change.
4. Derive `releaseId` from the app's version automatically.
5. Confirm boot rollback is safe with multiple Flutter engines or activity
   recreation before `markBootSuccessful()`.
6. Staged rollout, revocation, key rotation, download resume.

## Not planned yet

Dart code patching on mobile. On iOS it needs a forked engine and Dart VM; on
Android it conflicts with Play policy. Shorebird already covers this.

## Parked: desktop

A [macOS spike](../spikes/macos/README.md) partly passed; its results are in
[PLATFORMS.md](PLATFORMS.md).
