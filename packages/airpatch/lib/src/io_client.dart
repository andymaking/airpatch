import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:airpatch/src/api.dart';
import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const Duration _timeout = Duration(seconds: 30);
const int _maxEnvelopeBytes = 1024 * 1024;

Future<AirPatch> openAirPatch(AirPatchConfig config) async {
  final support = await getApplicationSupportDirectory();
  return IoAirPatch.open(
    config,
    root: Directory('${support.path}/airpatch'),
    client: http.Client(),
  );
}

void _log(String message) => debugPrint('AirPatch: $message');

class IoAirPatch extends AirPatch {
  IoAirPatch._(this._config, this._dir, this._client, this._state);

  static Future<IoAirPatch> open(
    AirPatchConfig config, {
    required Directory root,
    required http.Client client,
  }) async {
    config.checkUrl();
    if (!isSafePath(config.releaseId) || config.releaseId.contains('/')) {
      throw ArgumentError.value(config.releaseId, 'releaseId');
    }
    final dir = Directory('${root.path}/${config.releaseId}');
    var state = const BootState();
    try {
      await dir.create(recursive: true);
      // Patches made for an earlier release must never load.
      await for (final other in root.list()) {
        if (other.uri.pathSegments.where((s) => s.isNotEmpty).last !=
            config.releaseId) {
          await other.delete(recursive: true);
        }
      }
      state = _readState(dir).launch();
    } on FileSystemException catch (error) {
      _log('storage unavailable: $error');
    }
    final patch = IoAirPatch._(config, dir, client, state);
    await patch._start();
    return patch;
  }

  static BootState _readState(Directory dir) {
    final file = File('${dir.path}/state.json');
    if (!file.existsSync()) return const BootState();
    try {
      return BootState.fromJson(
        jsonDecode(file.readAsStringSync()) as Map<String, dynamic>,
      );
    } on Object catch (error) {
      // A damaged state file must not stop the app from starting.
      _log('ignoring damaged state: $error');
      return const BootState();
    }
  }

  final AirPatchConfig _config;
  final Directory _dir;
  final http.Client _client;
  BootState _state;
  Map<String, Uint8List> _files = const {};
  int? _patchNumber;
  Future<UpdateResult>? _running;

  @override
  int? get patchNumber => _patchNumber;

  @override
  Uint8List? read(String path) {
    final bytes = _files[path];
    return bytes == null ? null : Uint8List.fromList(bytes);
  }

  Directory _patchDir(int number) => Directory('${_dir.path}/patches/$number');

  void _save(BootState next) {
    _state = next;
    File('${_dir.path}/state.json.tmp')
      ..writeAsStringSync(jsonEncode(next.toJson()), flush: true)
      ..renameSync('${_dir.path}/state.json');
  }

  /// Records the boot attempt, then verifies and loads the current patch.
  Future<void> _start() async {
    try {
      _save(_state);
      final number = _state.current;
      if (number == null) return;
      try {
        _files = await _verified(number);
        _patchNumber = number;
      } on Exception catch (error) {
        _log('patch $number rejected: $error');
        _save(
          BootState(
            good: _state.good == number ? null : _state.good,
            highest: _state.highest,
            bad: [..._state.bad, number],
          ),
        );
      }
    } on FileSystemException catch (error) {
      _log('storage unavailable: $error');
    }
  }

  Future<Manifest> _openEnvelope(String envelope, int newerThan) =>
      openEnvelope(
        envelope,
        publicKey: _config.publicKey,
        appId: _config.appId,
        releaseId: _config.releaseId,
        channel: _config.channel,
        newerThan: newerThan,
      );

  /// Checks signature and hashes again on every load.
  Future<Map<String, Uint8List>> _verified(int number) async {
    final dir = _patchDir(number);
    final manifest = await _openEnvelope(
      await File('${dir.path}/.envelope').readAsString(),
      number - 1,
    );
    if (manifest.patchNumber != number) {
      throw const PatchRejected('patch number mismatch');
    }
    final files = <String, Uint8List>{};
    for (final file in manifest.files) {
      final bytes = await File('${dir.path}/${file.path}').readAsBytes();
      if (!file.matches(bytes)) throw PatchRejected('altered: ${file.path}');
      files[file.path] = bytes;
    }
    return Map.unmodifiable(files);
  }

  @override
  Future<void> markBootSuccessful() async {
    try {
      _save(_state.succeed());
    } on FileSystemException catch (error) {
      _log('could not confirm boot: $error');
    }
  }

  @override
  Future<UpdateResult> checkAndDownload() =>
      _running ??= _update().whenComplete(() => _running = null);

  Future<UpdateResult> _update() async {
    try {
      return await _download();
    } on Exception catch (error) {
      _log('update failed: $error');
      return UpdateResult(UpdateStatus.failed, '$error');
    }
  }

  Uri _url(List<String> segments) => _config.serverUrl.replace(
    pathSegments: [
      ..._config.serverUrl.pathSegments.where((s) => s.isNotEmpty),
      _config.appId,
      ...segments,
    ],
  );

  /// Returns null for 404; stops reading once [limit] is exceeded.
  Future<Uint8List?> _get(Uri url, int limit) async {
    final response = await _client
        .send(http.Request('GET', url))
        .timeout(_timeout);
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200) {
      throw HttpException('status ${response.statusCode}', uri: url);
    }
    final body = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(_timeout)) {
      body.add(chunk);
      if (body.length > limit) throw const PatchRejected('download too large');
    }
    return body.takeBytes();
  }

  Future<UpdateResult> _download() async {
    final raw = await _get(
      _url([_config.releaseId, _config.channel, 'latest.json']),
      _maxEnvelopeBytes,
    );
    if (raw == null) return const UpdateResult(UpdateStatus.upToDate);
    final envelope = utf8.decode(raw);
    final manifest = await _openEnvelope(envelope, 0);
    final number = manifest.patchNumber;
    if (number <= _state.highest) {
      return const UpdateResult(UpdateStatus.upToDate);
    }

    final staging = Directory('${_patchDir(number).path}.tmp');
    if (staging.existsSync()) await staging.delete(recursive: true);
    await staging.create(recursive: true);
    for (final file in manifest.files) {
      // ".envelope" is reserved; the CLI never publishes hidden files.
      if (file.path.startsWith('.')) throw const PatchRejected('hidden file');
      final bytes = await _get(_url(['files', file.sha256]), file.size);
      if (bytes == null || !file.matches(bytes)) {
        throw PatchRejected('bad download: ${file.path}');
      }
      final target = File('${staging.path}/${file.path}');
      await target.parent.create(recursive: true);
      await target.writeAsBytes(bytes, flush: true);
    }
    await File('${staging.path}/.envelope')
        .writeAsString(envelope, flush: true);
    final target = _patchDir(number);
    if (target.existsSync()) await target.delete(recursive: true);
    await staging.rename(target.path);
    _save(_state.stage(number));
    await _prune();
    return const UpdateResult(UpdateStatus.staged);
  }

  Future<void> _prune() async {
    final keep = {_state.good, _state.trial, _state.pending};
    await for (final entry in Directory('${_dir.path}/patches').list()) {
      final name = entry.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!keep.contains(int.tryParse(name))) {
        await entry.delete(recursive: true);
      }
    }
  }
}
