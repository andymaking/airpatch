import 'dart:convert';
import 'dart:io';

import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:airpatch_server/src/store.dart';
import 'package:airpatch_server/src/web.dart';
import 'package:shelf/shelf.dart';

/// App, release and channel names. Cannot start with a dot or hold a slash.
final _name = RegExp(r'^[A-Za-z0-9][A-Za-z0-9._+-]{0,63}$');
final _sha = RegExp(r'^[0-9a-f]{64}$');

/// Upload API (`/api/v1`) and public downloads (`/d`).
///
/// The server never holds a signing key. Devices verify every patch, so this
/// only protects ownership, quotas and storage.
class Hosting {
  Hosting(this._store, this._root);
  final Store _store;
  final Directory _root;

  int bytesUsed(String appId) {
    final dir = Directory('${_root.path}/$appId');
    if (!dir.existsSync()) return 0;
    return dir
        .listSync(recursive: true)
        .whereType<File>()
        .fold(0, (sum, file) => sum + file.lengthSync());
  }

  Response download(Request request, List<String> path) {
    final isFile =
        path.length == 3 && path[1] == 'files' && _sha.hasMatch(path[2]);
    final isLatest =
        path.length == 4 &&
        path[3] == 'latest.json' &&
        path.take(3).every(_name.hasMatch);
    final app = path.isEmpty ? null : _store.app(path.first);
    if (request.method != 'GET' ||
        !(isFile || isLatest) ||
        app == null ||
        app.disabled) {
      throw const Refused(404, 'Not found');
    }
    final file = File('${_root.path}/${path.join('/')}');
    if (!file.existsSync()) throw const Refused(404, 'Not found');
    return Response.ok(
      file.readAsBytesSync(),
      headers: {
        'content-type': 'application/octet-stream',
        'cache-control': isFile ? 'public, max-age=31536000' : 'no-cache',
        // Public, signed data.
        'access-control-allow-origin': '*',
      },
    );
  }

  /// `apps/<app>/files/<sha>` or
  /// `apps/<app>/releases/<release>/<channel>/latest.json`.
  Future<Response> upload(Request request, List<String> path) async {
    final header = request.headers['authorization'] ?? '';
    final key = header.startsWith('Bearer ')
        ? _store.findKey(header.substring(7))
        : null;
    if (key == null) throw const Refused(401, 'Invalid API key');

    final isFile =
        path.length == 4 && path[2] == 'files' && _sha.hasMatch(path[3]);
    final isLatest =
        path.length == 6 &&
        path[2] == 'releases' &&
        path[5] == 'latest.json' &&
        _name.hasMatch(path[3]) &&
        _name.hasMatch(path[4]);
    if (request.method != 'PUT' ||
        !(isFile || isLatest) ||
        path[0] != 'apps' ||
        !_name.hasMatch(path[1])) {
      throw const Refused(404, 'Not found');
    }
    final appId = path[1];
    final body = await readBody(request, isFile ? maxFileBytes : 1024 * 1024);
    // From here on there is no await, so quota checks cannot race.
    _claim(appId, key);
    return isFile
        ? _saveFile(appId, path[3], body, key)
        : _saveLatest(appId, path[3], path[4], body);
  }

  /// Uploads made with a lifetime key have no package limits.
  bool _unlimited(ApiKey key) => key.lifetimeSlot != null;

  Plan _planOf(int userId) =>
      _store.plan(_store.users().firstWhere((u) => u.id == userId).planId);

  void _claim(String appId, ApiKey key) {
    final app = _store.app(appId);
    if (app != null) {
      if (app.userId != key.userId) {
        throw const Refused(403, 'That app id belongs to another account');
      }
      if (app.disabled) throw const Refused(403, 'This app is blocked');
      return;
    }
    final owned = _store.apps().where((a) => a.userId == key.userId).length;
    if (!_unlimited(key) && owned >= _planOf(key.userId).maxApps) {
      throw const Refused(403, 'Your package has no room for another app');
    }
    _store.addApp(appId, key.userId);
  }

  Response _saveFile(String appId, String sha, List<int> body, ApiKey key) {
    if (PatchFile.of('upload', body).sha256 != sha) {
      throw const Refused(400, 'Content does not match its hash');
    }
    final used = _store
        .apps()
        .where((a) => a.userId == key.userId)
        .fold(0, (sum, a) => sum + bytesUsed(a.appId));
    final limit = _planOf(key.userId).maxMb * 1024 * 1024;
    if (!_unlimited(key) && used + body.length > limit) {
      throw const Refused(403, 'Storage limit reached');
    }
    _write('$appId/files/$sha', body);
    return Response(201);
  }

  Response _saveLatest(
    String appId,
    String release,
    String channel,
    List<int> body,
  ) {
    final manifest = _manifest(body);
    if (manifest.appId != appId ||
        manifest.releaseId != release ||
        manifest.channel != channel) {
      throw const Refused(400, 'Manifest does not match the upload path');
    }
    final missing = manifest.files.any(
      (f) => !File('${_root.path}/$appId/files/${f.sha256}').existsSync(),
    );
    if (missing) throw const Refused(400, 'Upload the files first');
    final path = '$appId/$release/$channel/latest.json';
    final current = File('${_root.path}/$path');
    if (current.existsSync() &&
        manifest.patchNumber <=
            _manifest(current.readAsBytesSync()).patchNumber) {
      throw const Refused(409, 'Patch number is not newer');
    }
    _write(path, body);
    return Response(201);
  }

  Manifest _manifest(List<int> envelope) {
    try {
      final json = jsonDecode(utf8.decode(envelope)) as Map<String, dynamic>;
      final bytes = base64Decode(json['manifest'] as String);
      return Manifest.fromJson(
        jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>,
      )..validateFiles();
    } on Object {
      // Untrusted input: any parse or type failure is a bad request.
      throw const Refused(400, 'Not a valid patch manifest');
    }
  }

  void _write(String path, List<int> bytes) {
    final file = File('${_root.path}/$path');
    file.parent.createSync(recursive: true);
    File('${file.path}.tmp')
      ..writeAsBytesSync(bytes)
      ..renameSync(file.path);
  }
}
