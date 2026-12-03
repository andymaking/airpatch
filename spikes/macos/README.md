# macOS external snapshot spike

Throwaway experiment, not product code: the loader does **no** verification.
Results are in [docs/PLATFORMS.md](../../docs/PLATFORMS.md).

To reproduce, in an empty directory:

1. `flutter create --platforms=macos --org com.example otaspike`
2. Make `lib/main.dart` show a `const marker = 'SPIKE-ORIGINAL'` and print
   `MARKER $marker` after the first frame.
3. Copy `MainFlutterWindow.swift` into `otaspike/macos/Runner/`.
4. Add `com.apple.security.network.client` to `Release.entitlements`.
5. `flutter build macos --release`, copy the app to `../loader.app`.
6. Change the marker to `SPIKE-PATCHED`, rebuild, copy to `../patched.app`.
7. Copy `run.py` beside those apps and run it:
   `SPIKE_SIGN_IDENTITY=<hash> python3 -I run.py`

The script serves patches on 127.0.0.1 and leaves sandbox containers named
`com.example.otaspike.*` in `~/Library/Containers`.
