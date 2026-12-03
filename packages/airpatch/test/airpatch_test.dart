import 'dart:convert';
import 'dart:io';

import 'package:airpatch/airpatch.dart';
import 'package:airpatch/src/io_client.dart';
import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  late Directory root;
  late KeyPairStrings keys;
  late Map<String, List<int>> site;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('airpatch');
    keys = await generateKeys();
    site = {};
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<void> publish(int number, String text, {String? serve}) async {
    final file = PatchFile.of('greeting.txt', utf8.encode(text));
    site['/demo/files/${file.sha256}'] = utf8.encode(serve ?? text);
    site['/demo/1/stable/latest.json'] = utf8.encode(
      await sealManifest(
        Manifest(
          appId: 'demo',
          releaseId: '1',
          channel: 'stable',
          patchNumber: number,
          files: [file],
        ),
        keys.privateKey,
      ),
    );
  }

  AirPatchConfig config({
    String release = '1',
    String url = 'https://u.test',
  }) => AirPatchConfig(
    appId: 'demo',
    releaseId: release,
    publicKey: keys.publicKey,
    serverUrl: Uri.parse(url),
  );

  /// Simulates one app launch.
  Future<IoAirPatch> launch({String release = '1'}) => IoAirPatch.open(
    config(release: release),
    root: root,
    client: MockClient((request) async {
      final body = site[request.url.path];
      return body == null
          ? http.Response('', 404)
          : http.Response.bytes(body, 200);
    }),
  );

  String? greeting(AirPatch patch) {
    final bytes = patch.read('greeting.txt');
    return bytes == null ? null : utf8.decode(bytes);
  }

  test('nothing published means up to date', () async {
    final app = await launch();
    expect((await app.checkAndDownload()).status, UpdateStatus.upToDate);
    expect(app.patchNumber, isNull);
  });

  test('a download applies on the next launch, not before', () async {
    await publish(1, 'v1');
    final first = await launch();
    expect((await first.checkAndDownload()).status, UpdateStatus.staged);
    expect(greeting(first), isNull);

    final second = await launch();
    expect(second.patchNumber, 1);
    expect(greeting(second), 'v1');
  });

  test('a confirmed patch survives and is not downloaded again', () async {
    await publish(1, 'v1');
    await (await launch()).checkAndDownload();
    await (await launch()).markBootSuccessful();
    final app = await launch();
    expect(greeting(app), 'v1');
    expect((await app.checkAndDownload()).status, UpdateStatus.upToDate);
  });

  test('an unconfirmed patch is rolled back', () async {
    await publish(1, 'v1');
    await (await launch()).checkAndDownload();
    await (await launch()).markBootSuccessful();
    await publish(2, 'v2');
    await (await launch()).checkAndDownload();
    expect(greeting(await launch()), 'v2'); // never confirmed
    final after = await launch();
    expect(greeting(after), 'v1');
    expect((await after.checkAndDownload()).status, UpdateStatus.upToDate);
  });

  test('wrong bytes from the server are never staged', () async {
    await publish(1, 'good', serve: 'evil');
    final app = await launch();
    expect((await app.checkAndDownload()).status, UpdateStatus.failed);
    expect((await launch()).patchNumber, isNull);
  });

  test('a file tampered with on disk is not loaded', () async {
    await publish(1, 'v1');
    await (await launch()).checkAndDownload();
    File('${root.path}/1/patches/1/greeting.txt').writeAsStringSync('evil');
    final app = await launch();
    expect(app.patchNumber, isNull);
    expect(greeting(app), isNull);
  });

  test('a new app release discards old patches', () async {
    await publish(1, 'v1');
    await (await launch()).checkAndDownload();
    final upgraded = await launch(release: '2');
    expect(upgraded.patchNumber, isNull);
    expect(Directory('${root.path}/1').existsSync(), isFalse);
  });

  test('damaged state falls back to the shipped app', () async {
    Directory('${root.path}/1').createSync(recursive: true);
    File('${root.path}/1/state.json').writeAsStringSync('{{{');
    expect((await launch()).patchNumber, isNull);
  });

  test('plain http is refused except on loopback', () {
    expect(
      () => config(url: 'http://example.com').checkUrl(),
      throwsArgumentError,
    );
    config(url: 'http://localhost:8080').checkUrl();
    config(url: 'https://example.com').checkUrl();
  });

  test('the asset bundle prefers patched files', () async {
    await publish(1, 'patched');
    await (await launch()).checkAndDownload();
    final bundle = (await launch()).bundle;
    expect(await bundle.loadString('greeting.txt'), 'patched');
  });
}
