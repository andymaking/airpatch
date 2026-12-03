# Platform support

Current scope is Android, iOS (content patches) and web. The desktop sections
are kept as research only.

Researched December 2026. Items marked **unverified** are hypotheses that a
spike must prove on a release build. Store rules change; re-read the primary
text before shipping.

## Windows

- Release builds keep Dart code in `data/app.so`, and the runner passes the
  data directory to the engine.
- **Unverified:** the runner can point the engine at a patched data directory
  under `%LOCALAPPDATA%`.
- Install directories such as `Program Files` are not user-writable.
- Antivirus and application-control policies may block unsigned downloaded
  libraries.
- Microsoft Store (MSIX) distribution has its own update rules; review them
  first.

## Linux

- Release builds keep Dart code in `lib/libapp.so` next to the executable.
- **Unverified:** the stock GTK embedder lets the runner select a patched
  snapshot from `~/.local/share/<app>/`. If not, a small launcher or an
  embedder change is needed.
- Snap and Flatpak have sandboxes and their own update channels; treat them as
  separate targets.
- Build per architecture (x64, arm64).

## Android

- Dart code is in `libapp.so`.
- **Unverified:** a custom `FlutterActivity` can pass `--aot-shared-library-name`
  to load a patched library from app-private storage. This is reported by third
  parties; current engine path checks and OS restrictions need testing.
- Patches are per ABI.
- **Policy risk:** Google Play's
  [Device and Network Abuse policy](https://support.google.com/googleplay/android-developer/answer/9888379)
  says apps must not download executable code such as dex or native `.so` files
  from outside Play, and must not update themselves outside Play's mechanism.
  The exception covers code run in a VM or interpreter. A plain downloaded
  `libapp.so` is native code, so assume snapshot swap is **not compliant on
  Play** unless you obtain advice otherwise. Keep it opt-in; it suits
  sideloaded, enterprise and other non-Play distribution.

## iOS

- Apps cannot load downloaded native code, and third-party apps cannot freely
  JIT-compile. Snapshot swap does not work.
- Code updates need an interpreter inside a modified Dart VM and engine.
  [Shorebird](https://docs.shorebird.dev/code-push/system-architecture/) takes
  this route. It means maintaining a fork against every Flutter release.
- Apple's [App Review Guideline 2.5.2](https://developer.apple.com/app-store/review/guidelines/)
  restricts downloaded code that introduces or changes features. The Developer
  Program License Agreement allows interpreted code under conditions, including
  not changing the app's primary purpose. Read both directly.
- Realistic first scope: tiers 1 and 2 only.

## macOS

Spike run 2026-12-03 on macOS 27.2.1, Apple silicon, Flutter 3.50.1
([code](../spikes/macos/README.md)). A sandboxed release app downloaded a
replacement `App.framework` into Application Support and booted it with the
stock engine, using the public
`FlutterDartProject(precompiledDartBundle:)` initializer. The installed app
bundle was not modified and still passed `codesign --verify`.

| App signing | Patch | Result |
|---|---|---|
| Ad-hoc, sandbox | Ad-hoc | New code ran |
| Apple Development, sandbox, hardened runtime | Same team | New code ran |
| Apple Development, sandbox, hardened runtime | Ad-hoc | Crash (SIGSEGV) in engine startup |
| Apple Development, sandbox, hardened runtime | Modified after signing | Crash (SIGSEGV) in engine startup |

Consequences for the design:

- With hardened runtime, sign each patch with the app's team identity.
- A bad patch crashes the app rather than falling back. The loader must record
  the boot trial before creating the engine, and should check the signature
  (for example with `SecStaticCodeCheckValidity`, untested) first.
- The first launch of a new patch was slow: the first frame took 9.4 s and
  15.9 s, against 0.4 s on relaunch (one sample each). The downloaded files
  carried the quarantine attribute, so a system security check is a likely but
  unconfirmed cause. Find the cause before relying on this.

**Not tested:** Developer ID signing, notarization, Mac App Store, Intel Macs,
a second machine, changed assets, apps with native plugins. macOS is therefore
not yet "supported".

- Mac App Store builds follow Apple's review rules. For direct distribution, a
  full-app updater (Sparkle) may be the simpler answer.

## Web

- No patching needed: deploy a new build.
- The work is cache control and notification:
  1. Publish `airpatch-version.json` with each deploy.
  2. Serve it and the entry files with `Cache-Control: no-cache`; give other
     files content-hashed or versioned URLs.
  3. Poll or check on focus, then prompt the user to reload.
- Check which service worker your Flutter version generates; a stale one can
  keep serving the old build.
- Keep the previous deploy available for rollback and for open tabs.

## Never patchable

Native code, new or upgraded native plugins, permissions and entitlements,
app icon and splash, Flutter or Dart SDK version.
