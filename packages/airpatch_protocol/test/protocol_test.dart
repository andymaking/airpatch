import 'dart:convert';

import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:test/test.dart';

PatchFile file(String path, [String text = 'hi']) =>
    PatchFile.of(path, utf8.encode(text));

Manifest manifest({
  int patch = 2,
  String appId = 'app',
  String release = '1.0.0+1',
  String channel = 'stable',
  List<PatchFile>? files,
}) => Manifest(
  appId: appId,
  releaseId: release,
  channel: channel,
  patchNumber: patch,
  files: files ?? [file('assets/a.txt')],
);

void main() {
  late KeyPairStrings keys;
  setUpAll(() async => keys = await generateKeys());

  Future<Manifest> open(
    String envelope, {
    String? publicKey,
    int newerThan = 1,
  }) => openEnvelope(
    envelope,
    publicKey: publicKey ?? keys.publicKey,
    appId: 'app',
    releaseId: '1.0.0+1',
    channel: 'stable',
    newerThan: newerThan,
  );

  Future<String> seal(Manifest m) => sealManifest(m, keys.privateKey);

  final rejected = throwsA(isA<PatchRejected>());

  test('accepts a correctly signed manifest', () async {
    final result = await open(await seal(manifest()));
    expect(result.patchNumber, 2);
    expect(result.files.single.path, 'assets/a.txt');
  });

  test('rejects a signature from another key', () async {
    final other = await generateKeys();
    final envelope = await seal(manifest());
    await expectLater(open(envelope, publicKey: other.publicKey), rejected);
  });

  test('rejects a manifest edited after signing', () async {
    final json = jsonDecode(await seal(manifest())) as Map<String, dynamic>;
    final body = utf8
        .decode(base64Decode(json['manifest'] as String))
        .replaceFirst('"patchNumber":2', '"patchNumber":9');
    json['manifest'] = base64Encode(utf8.encode(body));
    await expectLater(open(jsonEncode(json)), rejected);
  });

  test('rejects another app, release or channel', () async {
    for (final m in [
      manifest(appId: 'x'),
      manifest(release: '2.0.0'),
      manifest(channel: 'beta'),
    ]) {
      await expectLater(open(await seal(m)), rejected);
    }
  });

  test('rejects an old or replayed patch number', () async {
    await expectLater(
      open(await seal(manifest(patch: 2)), newerThan: 2),
      rejected,
    );
  });

  test('rejects unsafe paths', () async {
    const unsafe = [
      '../x',
      '/etc/passwd',
      'a/../../b',
      r'a\b',
      '',
      'a//b',
      '.',
    ];
    for (final path in unsafe) {
      await expectLater(
        open(await seal(manifest(files: [file(path)]))),
        rejected,
        reason: path,
      );
    }
  });

  test('rejects duplicate paths and oversized files', () async {
    await expectLater(
      open(await seal(manifest(files: [file('a'), file('a')]))),
      rejected,
    );
    final huge = PatchFile(path: 'a', size: maxFileBytes + 1, sha256: 'a' * 64);
    await expectLater(open(await seal(manifest(files: [huge]))), rejected);
  });

  test('rejects garbage input', () async {
    await expectLater(open('not json'), rejected);
    await expectLater(open('{"manifest":1}'), rejected);
  });

  test('file matches only the exact bytes', () {
    final f = file('a', 'hello');
    expect(f.matches(utf8.encode('hello')), isTrue);
    expect(f.matches(utf8.encode('hellO')), isFalse);
  });

  group('boot state', () {
    const start = BootState();

    test('a staged patch goes on trial at next launch', () {
      final booted = start.stage(1).launch();
      expect(booted.current, 1);
      expect(booted.onTrial, isTrue);
    });

    test('success promotes the trial', () {
      final ok = start.stage(1).launch().succeed();
      expect(ok.onTrial, isFalse);
      expect(ok.launch().current, 1);
    });

    test('an unconfirmed trial rolls back to the previous good patch', () {
      final good = start.stage(1).launch().succeed();
      final next = good.stage(2).launch().launch();
      expect(next.current, 1);
      expect(next.bad, contains(2));
    });

    test('rolls back to the shipped app when nothing was good', () {
      expect(start.stage(1).launch().launch().current, isNull);
    });

    test('highest never goes backwards after rollback', () {
      expect(start.stage(3).launch().launch().highest, 3);
    });

    test('survives a JSON round trip', () {
      final s = start.stage(1).launch().succeed().stage(2);
      expect(BootState.fromJson(s.toJson()).toJson(), s.toJson());
    });
  });
}
