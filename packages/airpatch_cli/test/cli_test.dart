import 'dart:convert';
import 'dart:io';

import 'package:airpatch_cli/airpatch_cli.dart';
import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  late KeyPairStrings keys;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('airpatch_cli');
    keys = await generateKeys();
    File(p.join(tmp.path, 'content', 'assets', 'greeting.txt'))
      ..createSync(recursive: true)
      ..writeAsStringSync('hello');
    File(p.join(tmp.path, 'content', '.DS_Store')).writeAsStringSync('junk');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  Future<Manifest> publish({String appId = 'demo'}) => publishPatch(
    appId: appId,
    releaseId: '1.0.0+1',
    channel: 'stable',
    content: Directory(p.join(tmp.path, 'content')),
    out: Directory(p.join(tmp.path, 'out')),
    privateKey: keys.privateKey,
  );

  File out(String relative) => File(p.join(tmp.path, 'out', relative));

  test('publishes a verifiable envelope and content-addressed files', () async {
    await publish();
    final manifest = await openEnvelope(
      out('demo/1.0.0+1/stable/latest.json').readAsStringSync(),
      publicKey: keys.publicKey,
      appId: 'demo',
      releaseId: '1.0.0+1',
      channel: 'stable',
      newerThan: 0,
    );
    final file = manifest.files.single;
    expect(file.path, 'assets/greeting.txt');
    expect(out('demo/files/${file.sha256}').readAsStringSync(), 'hello');
  });

  test('increments the patch number', () async {
    expect((await publish()).patchNumber, 1);
    expect((await publish()).patchNumber, 2);
  });

  test('refuses names that would escape the output directory', () async {
    await expectLater(publish(appId: '..'), throwsArgumentError);
  });

  test('keygen writes keys and never overwrites them', () async {
    final dir = Directory(p.join(tmp.path, 'keys'));
    final publicKey = await writeKeys(dir);
    expect(base64Decode(publicKey), hasLength(32));
    expect(File(p.join(dir.path, 'airpatch.key')).existsSync(), isTrue);
    await expectLater(writeKeys(dir), throwsStateError);
  });

  test('stamps a web build with its id', () {
    stampWebBuild(tmp, '42');
    final json = File(p.join(tmp.path, 'airpatch-version.json'));
    expect(jsonDecode(json.readAsStringSync()), {'buildId': '42'});
  });
}
