import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class AirPatchConfig {
  const AirPatchConfig({
    required this.appId,
    required this.releaseId,
    required this.publicKey,
    required this.serverUrl,
    this.channel = 'stable',
  });

  final String appId;

  /// Identifies the shipped build. On mobile, change it with every store
  /// release. On web, pass the same value as `airpatch web-stamp --build-id`.
  final String releaseId;

  /// Base64 Ed25519 public key from `airpatch keygen`. Unused on web.
  final String publicKey;

  /// Where the `airpatch patch` output is hosted. Unused on web.
  final Uri serverUrl;
  final String channel;

  void checkUrl() {
    const loopback = {'localhost', '127.0.0.1', '::1'};
    final local =
        serverUrl.scheme == 'http' && loopback.contains(serverUrl.host);
    if (serverUrl.scheme != 'https' && !local) {
      throw ArgumentError.value(serverUrl, 'serverUrl', 'must use https');
    }
  }
}

enum UpdateStatus {
  upToDate,

  /// Mobile: downloaded, applies on the next launch.
  staged,

  /// Web: a newer deploy exists; call [AirPatch.reload].
  available,
  failed,
}

@immutable
class UpdateResult {
  const UpdateResult(this.status, [this.reason]);
  final UpdateStatus status;
  final String? reason;
}

abstract class AirPatch {
  /// The content patch in use, or null for the shipped app.
  int? get patchNumber;

  /// A patched file, or null if the patch does not provide it.
  Uint8List? read(String path);

  /// Looks in the patch first, then in the app's own assets.
  AssetBundle get bundle => _PatchedBundle(this);

  /// Call once the app has started properly, or the patch is rolled back.
  Future<void> markBootSuccessful();

  /// Never throws for network or verification problems.
  Future<UpdateResult> checkAndDownload();

  /// Web only: loads the new deploy. Does nothing elsewhere.
  void reload() {}
}

class _PatchedBundle extends CachingAssetBundle {
  _PatchedBundle(this._patch);
  final AirPatch _patch;

  @override
  Future<ByteData> load(String key) async {
    final bytes = _patch.read(key);
    return bytes == null ? rootBundle.load(key) : ByteData.sublistView(bytes);
  }
}
