# Architecture

> **As built (0.1.0):** tier 1 for Android and iOS, plus web deploy detection,
> with static hosting instead of an update API. The rest of this page is the
> longer-term design; [PROTOCOL.md](PROTOCOL.md) describes what exists.

## The core problem

Flutter release builds compile Dart ahead of time into machine code. There is
no script bundle to swap, as there is in React Native. Updating Dart code means
either loading a different compiled snapshot, or shipping a runtime that can
interpret changed code.

## Update tiers

| Tier | Updates | Mechanism | Platforms | Difficulty |
|---|---|---|---|---|
| 1. Content | Config, flags, translations, images and data read through AirPatch | Signed files loaded at runtime | All native; web uses redeploy | Low |
| 2. Remote UI | Screens described as data | [`rfw`](https://pub.dev/packages/rfw) (Remote Flutter Widgets) | All | Medium |
| 3. Snapshot swap | Dart code | Load a replacement AOT snapshot | Desktop, Android | Medium to high |
| 4. Interpreted patch | Dart code | Modified Dart VM and engine | iOS | Very high |
| Web | Everything | Deploy, detect new version, reload | Web | Low |

Build web and tiers 1 and 2 knowing they are useful even if tier 4 is never
attempted. Tier 3 availability depends on the spikes in
[ROADMAP.md](ROADMAP.md).

Tier 1 does not transparently replace bundled assets: the app must load them
through the AirPatch asset bundle.

Tier 2 can only compose widgets and actions already compiled into the app.

## Components

```
Developer machine                Server                     User device
┌───────────────┐   upload   ┌──────────────┐   check   ┌────────────────┐
│ airpatch CLI  │──────────▶ │ Update API   │ ◀──────── │ airpatch plugin│
│ build, diff,  │            │ Metadata DB  │  manifest │ verify, store, │
│ sign          │            │ Artifact CDN │ ────────▶ │ load, rollback │
└───────────────┘            └──────────────┘           └────────────────┘
```

- **CLI:** builds releases and patches, computes diffs, signs locally.
- **Server:** stores releases and patches, handles channels, staged rollout and
  rollback. It cannot forge a patch because it has no private key.
- **Plugin:** checks, downloads, verifies, stages and boots patches.
- **Protocol package:** models and verification shared by CLI, server and
  plugin.

## Release identity

A compiled snapshot only works with the engine and build it was made for. Each
release has a **fingerprint** covering:

- app ID, version and build number
- platform and CPU architecture
- Flutter engine revision and Dart version
- native dependency set and build flavor
- hash of the base snapshot

The CLI refuses to create a patch if native code, plugins or the SDK changed.

## Client lifecycle

```
idle ─▶ checking ─▶ downloading ─▶ verifying ─▶ staged
                                                  │ next launch
                                                  ▼
                       active ◀── success ── booting (on trial)
                                                  │ never confirmed
                                                  ▼
                              previous good patch, else shipped binary
```

- A staged patch is marked "on trial" before it is loaded.
- `markBootSuccessful()`, called after the first frame, promotes it.
- If the next launch finds a trial that was never promoted, the patch is
  blacklisted and the previous good version loads.
- For code patches, snapshot selection happens in native code **before** the
  Flutter engine starts, so rollback cannot depend on Dart running. That native
  loader also verifies the patch before loading it.

## On-device storage

Patches live in the app's private or per-user data directory, never in the
install directory (which is often read-only or signature-protected).

```
<app support>/airpatch/
  state.json          # written atomically
  patches/<number>/
    manifest.json
    manifest.sig
    payload...
```

State is bound to the release fingerprint. After a store or installer update,
old patches are discarded.
