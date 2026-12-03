# Add AirPatch to an existing app

For Android, iOS and web. Needs Flutter 3.50 or newer.

On Android and iOS you can update **content files only** (text, JSON, images,
other assets), not Dart code. On web, a redeploy updates everything.

Replace `myapp`, `updates.example.com` and `/path/to/...` with your own values.

## 1. Add the package

In your app's `pubspec.yaml`:

```yaml
dependencies:
  airpatch:
    git:
      url: https://github.com/andymaking/airpatch.git
      path: packages/airpatch
      ref: 5d4bb11a0049c821455e2e53ae05a5af87b9836e
```

```bash
flutter pub get
```

`ref` pins the version. Change it when you want a newer one.

## 2. Install the command-line tool

```bash
dart pub global activate --source git https://github.com/andymaking/airpatch.git --git-path packages/airpatch_cli
```

If your shell cannot find `airpatch`, add `~/.pub-cache/bin` to `PATH`, or use
`dart pub global run airpatch_cli:airpatch` in its place.

## 3. Allow internet on Android

In `android/app/src/main/AndroidManifest.xml`, above `<application`:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
```

iOS and web need no setup.

## 4. Create signing keys, once per app

```bash
airpatch keygen --out /path/to/myapp-keys
```

Keep this folder outside any repository and back it up. The public key goes in
your app. Never share or commit `airpatch.key`.

## 5. Start the updater

In `lib/main.dart`, keeping your existing app widget:

```dart
import 'dart:async';

import 'package:airpatch/airpatch.dart';
import 'package:flutter/material.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  AirPatch? airPatch;
  try {
    airPatch = await initializeAirPatch(
      AirPatchConfig(
        appId: 'myapp',
        releaseId: const String.fromEnvironment(
          'RELEASE',
          defaultValue: '1.0.0+1',
        ),
        publicKey: 'PASTE_PUBLIC_KEY',
        serverUrl: Uri.parse('https://updates.example.com'),
      ),
    );
  } on Exception catch (e) {
    debugPrint('Updates unavailable: $e'); // The app still starts.
  }

  Widget app = const MyApp();
  if (airPatch != null) {
    app = DefaultAssetBundle(bundle: airPatch.bundle, child: app);
  }
  runApp(app);

  WidgetsBinding.instance.addPostFrameCallback((_) async {
    // Without this call the patch is rolled back on the next launch.
    await airPatch?.markBootSuccessful();
    unawaited(airPatch?.checkAndDownload());
  });
}
```

Keep whichever Material import your app already uses. Flutter 3.50 marks
`package:flutter/material.dart` as deprecated in favour of
`package:material_ui/material_ui.dart`.

Each read of `airPatch.bundle` creates a new object, so store it if you use it
elsewhere.

## 6. Make content patchable

Only content read through AirPatch can change. Put it in assets, list them in
`pubspec.yaml`, and load them like this:

```dart
final text = await DefaultAssetBundle.of(context)
    .loadString('assets/content/home.json');
```

Hard-coded strings and `rootBundle` calls are not affected. Replacing images
used by `Image.asset` has not been tested.

On web, `checkAndDownload()` returns `available` after a redeploy. Show a button
that calls `airPatch.reload()`; see [the demo](../lib/main.dart).

## 7. Release the app once

This build must reach users before any patch can.

```bash
flutter build appbundle --release --dart-define=RELEASE=1.0.0+1
```

```bash
flutter build ipa --release --dart-define=RELEASE=1.0.0+1
```

**Use a new `RELEASE` value for every store release**, or old patches will apply
to the new build.

## 8. Publish a mobile patch

Make a folder that mirrors your asset paths, such as
`patch/assets/content/home.json`. It must contain **all** your overrides.

```bash
airpatch patch --app-id myapp --release 1.0.0+1 --content /path/to/patch --out /path/to/site --key /path/to/myapp-keys/airpatch.key
```

Upload the contents of `site` to the folder that `serverUrl` points to. Keep
your local `site` folder: it tracks patch numbers.

Users download on one launch and see the change on the next. To undo, publish
the earlier content again; an empty folder restores the shipped assets.

## 9. Deploy a web update

```bash
flutter build web --release --dart-define=RELEASE=web-2
```

```bash
airpatch web-stamp --build build/web --build-id web-2
```

Upload `build/web`, using a new ID each time. Have your host send
`Cache-Control: no-cache`.

## 10. Check before going live

- [ ] Tested on a real Android phone and iPhone with your real host
- [ ] Patch published, app opened, closed fully and reopened: change appears
- [ ] App starts with the network off
- [ ] Undo tested
- [ ] Read the known gaps in [SECURITY.md](SECURITY.md)
