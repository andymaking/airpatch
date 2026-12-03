import 'dart:convert';
import 'dart:js_interop';

import 'package:airpatch/src/api.dart';
import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

Future<AirPatch> openAirPatch(AirPatchConfig config) async =>
    _WebAirPatch(config);

/// On web the deploy itself is the patch: detect a new one and reload.
class _WebAirPatch extends AirPatch {
  _WebAirPatch(this._config);
  final AirPatchConfig _config;

  @override
  int? get patchNumber => null;

  @override
  Uint8List? read(String path) => null;

  @override
  Future<void> markBootSuccessful() async {}

  @override
  Future<UpdateResult> checkAndDownload() async {
    try {
      // Resolved against <base href>; the query defeats intermediate caches.
      final url = Uri.parse(web.document.baseURI)
          .resolve('airpatch-version.json')
          .replace(
            queryParameters: {'t': '${DateTime.now().millisecondsSinceEpoch}'},
          );
      final response = await web.window
          .fetch(url.toString().toJS, web.RequestInit(cache: 'no-store'))
          .toDart
          .timeout(const Duration(seconds: 15));
      if (!response.ok) {
        return UpdateResult(UpdateStatus.failed, 'status ${response.status}');
      }
      final text = (await response.text().toDart).toDart;
      final buildId = (jsonDecode(text) as Map)['buildId'];
      return UpdateResult(
        buildId is String && buildId != _config.releaseId
            ? UpdateStatus.available
            : UpdateStatus.upToDate,
      );
    } on Object catch (error) {
      // Browser failures arrive as JS objects, not only Dart exceptions.
      debugPrint('AirPatch: update check failed: $error');
      return UpdateResult(UpdateStatus.failed, '$error');
    }
  }

  @override
  void reload() => web.window.location.reload();
}
