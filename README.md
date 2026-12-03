# AirPatch (working name)

Over-the-air updates for Flutter apps on Android, iOS and web.

Repository: <https://github.com/andymaking/airpatch>

> **Early version (0.1.0).** On GitHub but not on pub.dev, not independently
> reviewed, and not yet tried on a physical phone. No licence has been chosen.

## What it updates

| Platform | What you can push | How it applies |
|---|---|---|
| Android | Content files: text, JSON, images and other assets | Next launch |
| iOS | Content files | Next launch |
| Web | The whole app (redeploy) | User reloads |

**Dart code cannot be pushed to Android or iOS.** Release builds are native
code; see [docs/PLATFORMS.md](docs/PLATFORMS.md). Desktop is out of scope.

## Add it to an app

```yaml
dependencies:
  airpatch:
    git:
      url: https://github.com/andymaking/airpatch.git
      path: packages/airpatch
      ref: 5d4bb11a0049c821455e2e53ae05a5af87b9836e
```

Full walkthrough: [docs/INTEGRATION.md](docs/INTEGRATION.md).

```dart
final airPatch = await initializeAirPatch(
  AirPatchConfig(
    appId: 'demo',
    releaseId: '1.0.0+1', // change with every store release
    publicKey: 'base64 public key from keygen',
    serverUrl: Uri.parse('https://updates.example.com'),
  ),
);
```

- Load patchable assets through `airPatch.bundle`, or wrap your app in
  `DefaultAssetBundle(bundle: airPatch.bundle, ...)`. `airPatch.read(path)`
  returns a patched file's bytes.
- Call `airPatch.markBootSuccessful()` after the first frame. Without it the
  patch is rolled back on the next launch.
- Then call `airPatch.checkAndDownload()` in the background.
- Android release builds need the `INTERNET` permission in the main manifest.

[lib/main.dart](lib/main.dart) is a working example.

## Publish a patch (Android and iOS)

In a clone of this repository, run these from its root with the Flutter 3.50.1
`dart`. To use the tool without cloning, see
[the integration guide](docs/INTEGRATION.md#2-install-the-command-line-tool).

```bash
dart run packages/airpatch_cli/bin/airpatch.dart keygen --out .airpatch
```

```bash
dart run packages/airpatch_cli/bin/airpatch.dart patch --app-id demo --release 1.0.0+1 --content content --out .airpatch/site --key .airpatch/airpatch.key
```

`content/` mirrors asset keys: to replace `assets/content/message.txt`, create
`content/assets/content/message.txt`. Each patch is the **complete** set of
overrides, not a change on top of the previous one.

Upload `.airpatch/site` to any static HTTPS host. Never upload
`airpatch.key`, and back it up.

- **Undo a patch:** publish the earlier content again. An empty content folder
  returns apps to their shipped assets.
- **Images:** replacing an existing image used by `Image.asset` through the
  patched bundle has not been tested. For new files, use `read()`.

## Publish a web update

```bash
flutter build web --release --dart-define=AIRPATCH_RELEASE=web-2
```

```bash
dart run packages/airpatch_cli/bin/airpatch.dart web-stamp --build build/web --build-id web-2
```

Deploy `build/web`. Open pages see the new id at their next check and can call
`airPatch.reload()`. Use a new build id every time, and have your host send
`Cache-Control: no-cache`.

## Try the demo locally

1. Generate keys and publish a patch as above.
2. Serve it:

```bash
python3 -m http.server 8787 --bind 127.0.0.1 --directory .airpatch/site
```

3. Run with `--dart-define=AIRPATCH_PUBLIC_KEY=<public key>`. On an Android
   emulator or device also run:

```bash
adb reverse tcp:8787 tcp:8787
```

4. Launch once to download, then restart the app to see the patch.

## Documentation

- [Website, admin and patch hosting](server/README.md)
- [Add it to an existing app](docs/INTEGRATION.md)
- [Architecture](docs/ARCHITECTURE.md)
- [Platform support](docs/PLATFORMS.md)
- [Formats, CLI and API](docs/PROTOCOL.md)
- [Security](docs/SECURITY.md)
- [Roadmap](docs/ROADMAP.md)
- [Monetization plan](docs/MONETIZATION.md)
- [Contributor and agent instructions](CLAUDE.md)
