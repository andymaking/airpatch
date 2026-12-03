import 'dart:io';

import 'package:airpatch_cli/airpatch_cli.dart';
import 'package:args/args.dart';

const _usage = '''
airpatch keygen    --out <dir>
airpatch patch     --app-id <id> --release <id> --content <dir>
                   --out <dir> [--channel stable] [--key <file>]
airpatch web-stamp --build <dir> --build-id <id>

patch reads the private key from --key or the AIRPATCH_PRIVATE_KEY variable.''';

Future<void> main(List<String> args) async {
  final parser = ArgParser();
  parser.addCommand('keygen').addOption('out');
  final patch = parser.addCommand('patch');
  for (final name in ['app-id', 'release', 'content', 'out', 'key']) {
    patch.addOption(name);
  }
  patch.addOption('channel', defaultsTo: 'stable');
  parser.addCommand('web-stamp')
    ..addOption('build')
    ..addOption('build-id');

  try {
    await _run(parser.parse(args).command);
  } on Exception catch (error) {
    _fail('$error');
  } on ArgumentError catch (error) {
    _fail('$error');
  } on StateError catch (error) {
    _fail(error.message);
  }
}

void _fail(String message) {
  stderr.writeln('$message\n\n$_usage');
  exitCode = 64;
}

Future<void> _run(ArgResults? command) async {
  if (command == null) {
    stdout.writeln(_usage);
    return;
  }
  String need(String name) =>
      command.option(name) ?? (throw ArgumentError('missing --$name'));

  switch (command.name) {
    case 'keygen':
      final publicKey = await writeKeys(Directory(need('out')));
      stdout.writeln('Public key (embed in your app): $publicKey');
      stdout.writeln('Keep airpatch.key secret and backed up.');
    case 'patch':
      final keyFile = command.option('key');
      final key = keyFile != null
          ? File(keyFile).readAsStringSync().trim()
          : Platform.environment['AIRPATCH_PRIVATE_KEY'];
      if (key == null) throw ArgumentError('no private key given');
      final manifest = await publishPatch(
        appId: need('app-id'),
        releaseId: need('release'),
        channel: need('channel'),
        content: Directory(need('content')),
        out: Directory(need('out')),
        privateKey: key,
      );
      stdout.writeln(
        'Published patch ${manifest.patchNumber} '
        '(${manifest.files.length} files)',
      );
    case 'web-stamp':
      stampWebBuild(Directory(need('build')), need('build-id'));
      stdout.writeln('Stamped web build');
  }
}
