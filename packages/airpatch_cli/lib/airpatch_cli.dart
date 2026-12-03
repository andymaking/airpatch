import 'dart:convert';
import 'dart:io';

import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;

/// Writes `airpatch.key` and `airpatch.pub`; returns the public key.
Future<String> writeKeys(Directory dir) async {
  final secret = File(p.join(dir.path, 'airpatch.key'));
  if (secret.existsSync()) {
    throw StateError('${secret.path} already exists');
  }
  final keys = await generateKeys();
  dir.createSync(recursive: true);
  secret.createSync(exclusive: true);
  // Restrict access before the secret is written.
  if (!Platform.isWindows) Process.runSync('chmod', ['600', secret.path]);
  secret.writeAsStringSync(keys.privateKey);
  File(p.join(dir.path, 'airpatch.pub')).writeAsStringSync(keys.publicKey);
  return keys.publicKey;
}

void _checkName(String label, String value) {
  if (!isSafePath(value) || value.contains('/')) {
    throw ArgumentError.value(value, label, 'not a valid name');
  }
}

int _lastPatchNumber(File latest) {
  if (!latest.existsSync()) return 0;
  final envelope = jsonDecode(latest.readAsStringSync()) as Map;
  final body = utf8.decode(base64Decode(envelope['manifest'] as String));
  return (jsonDecode(body) as Map)['patchNumber'] as int;
}

/// Signs every file under [content] and writes a static site into [out].
Future<Manifest> publishPatch({
  required String appId,
  required String releaseId,
  required String channel,
  required Directory content,
  required Directory out,
  required String privateKey,
}) async {
  _checkName('app-id', appId);
  _checkName('release', releaseId);
  _checkName('channel', channel);
  if (!content.existsSync()) {
    throw ArgumentError.value(content.path, 'content', 'no such directory');
  }

  final store = Directory(p.join(out.path, appId, 'files'))
    ..createSync(recursive: true);
  final files = <PatchFile>[];
  final sources = content.listSync(recursive: true).whereType<File>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final source in sources) {
    final parts = p.split(p.relative(source.path, from: content.path));
    if (parts.any((part) => part.startsWith('.'))) continue;
    final bytes = source.readAsBytesSync();
    final file = PatchFile.of(parts.join('/'), bytes);
    File(p.join(store.path, file.sha256)).writeAsBytesSync(bytes);
    files.add(file);
  }

  final latest = File(
    p.join(out.path, appId, releaseId, channel, 'latest.json'),
  );
  final manifest = Manifest(
    appId: appId,
    releaseId: releaseId,
    channel: channel,
    patchNumber: _lastPatchNumber(latest) + 1,
    files: files,
  )..validateFiles();

  // Written last and renamed, so clients never see a half-published patch.
  latest.parent.createSync(recursive: true);
  File('${latest.path}.tmp')
    ..writeAsStringSync(await sealManifest(manifest, privateKey))
    ..renameSync(latest.path);
  return manifest;
}

/// Records the build id that running web clients compare against.
void stampWebBuild(Directory build, String buildId) {
  File(p.join(build.path, 'airpatch-version.json'))
      .writeAsStringSync(jsonEncode({'buildId': buildId}));
}

/// Uploads one published patch from [site] to an AirPatch server.
///
/// [site] is the `--out` folder of [publishPatch]. The manifest goes last, so
/// devices never see a patch whose files are missing.
Future<void> pushPatch({
  required Uri server,
  required String apiKey,
  required String appId,
  required String releaseId,
  required String channel,
  required Directory site,
}) async {
  _checkName('app-id', appId);
  _checkName('release', releaseId);
  _checkName('channel', channel);
  final host = server.host;
  final local =
      host == 'localhost' || host == '127.0.0.1' || host.endsWith('.localhost');
  // The API key must not travel unencrypted.
  if (server.scheme != 'https' && !(server.scheme == 'http' && local)) {
    throw ArgumentError.value(server, 'server', 'must use https');
  }
  final latest = File(
    p.join(site.path, appId, releaseId, channel, 'latest.json'),
  );
  if (!latest.existsSync()) {
    throw ArgumentError.value(latest.path, 'dir', 'run `airpatch patch` first');
  }
  final envelope =
      jsonDecode(latest.readAsStringSync()) as Map<String, dynamic>;
  final manifest = Manifest.fromJson(
    jsonDecode(utf8.decode(base64Decode(envelope['manifest'] as String)))
        as Map<String, dynamic>,
  );

  final client = http.Client();
  Future<void> put(List<String> path, File source) async {
    final request =
        http.Request(
            'PUT',
            server.replace(pathSegments: ['api', 'v1', 'apps', appId, ...path]),
          )
          ..followRedirects = false
          ..headers['authorization'] = 'Bearer $apiKey'
          ..bodyBytes = source.readAsBytesSync();
    final response = await client
        .send(request)
        .timeout(const Duration(minutes: 2));
    await response.stream.drain<void>();
    if (response.statusCode != 201) {
      throw HttpException(
        'Upload refused (${response.statusCode}): ${path.join('/')}',
      );
    }
  }

  try {
    for (final sha in {for (final f in manifest.files) f.sha256}) {
      await put(['files', sha], File(p.join(site.path, appId, 'files', sha)));
    }
    await put(['releases', releaseId, channel, 'latest.json'], latest);
  } finally {
    client.close();
  }
}
