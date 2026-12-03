# CLAUDE.md

Instructions for AI agents and contributors working in this repository.

## Project

An over-the-air (OTA) update system for Flutter apps on Android, iOS and web. Working name: **AirPatch** (name availability on pub.dev
and trademarks has not been checked).

**Status:** 0.1.0 built for **Android, iOS and web only**. Mobile gets content
patches; web gets deploy detection. Desktop is out of scope (see `spikes/`).

Repository: <https://github.com/andymaking/airpatch> (public). Users install
`packages/airpatch` from it by Git reference.

## Read first

| Doc | Contents |
|---|---|
| [docs/INTEGRATION.md](docs/INTEGRATION.md) | Adding AirPatch to an existing app |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Components, update tiers, client lifecycle |
| [docs/PLATFORMS.md](docs/PLATFORMS.md) | Per-platform feasibility, limits, store rules |
| [docs/PROTOCOL.md](docs/PROTOCOL.md) | Manifest, server API, CLI, Dart API |
| [docs/SECURITY.md](docs/SECURITY.md) | Threat model and mandatory controls |
| [docs/ROADMAP.md](docs/ROADMAP.md) | Phases, spikes, exit criteria |

## Toolchain

Flutter 3.50.1 / Dart 3.14.0, installed at `~/development/flutter3.50.1`.
The `flutter` first on a non-interactive shell's `PATH` may be older, so call
this SDK explicitly.

```bash
~/development/flutter3.50.1/bin/flutter pub get
```

```bash
~/development/flutter3.50.1/bin/flutter analyze
```

```bash
~/development/flutter3.50.1/bin/flutter test
```

`flutter test` covers one package at a time: run it in the root and
`packages/airpatch`, and `dart test` in the two pure Dart packages and in
`server/`. The repository is public: secrets live only in `server/.env`.

## Layout

```
packages/
  airpatch/            # Flutter plugin: io_client (mobile), web_client
  airpatch_protocol/   # Pure Dart: manifest, signing, boot state
  airpatch_cli/        # keygen, patch, push, web-stamp
server/                # Website, admin subdomain, patch hosting (SQLite)
lib/                   # Demo app
spikes/                # Throwaway experiments
```

## Rules that must not be broken

1. **Verify before use.** No downloaded byte is loaded, extracted or executed
   before the manifest signature and artifact SHA-256 are checked on the device.
2. **Always recoverable.** The binary shipped in the installer or store build
   is never modified or deleted. A patch that fails to boot is rolled back
   automatically.
3. **Never block startup on the network.** Check and download in the
   background; apply on the next launch.
4. **Exact release match.** A patch applies only to the `releaseId` it was
   published for.
5. **Private keys stay with the developer.** The server never holds a signing
   key and none is ever committed.
6. **No overclaiming.** A platform or tier is "supported" only after its test
   on a real release build passes. Debug-mode results do not count.
7. **Store policy is a feature.** Anything that could break App Store or Play
   rules is opt-in and documented in `docs/PLATFORMS.md`.

## Working conventions

- Run the feasibility spike in `docs/ROADMAP.md` before building on an
  unproven loading mechanism. Record the result, including failures.
- Write the failing test first; keep coverage at 80% or above.
- Verification, manifest parsing and boot-state decisions live in pure Dart so
  they are testable without a device.
- Immutable models, small focused files (under 800 lines), no silent `catch`.
- Updater failures are logged and reported, and never crash the host app.
- Conventional commits (`feat:`, `fix:`, `docs:` ...).
- Changing the manifest or API means updating `docs/PROTOCOL.md` in the same
  change.
