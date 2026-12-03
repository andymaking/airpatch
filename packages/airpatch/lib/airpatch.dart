/// Over-the-air updates: content patches on mobile, deploy detection on web.
library;

import 'package:airpatch/src/api.dart';
import 'package:airpatch/src/io_client.dart'
    if (dart.library.js_interop) 'package:airpatch/src/web_client.dart'
    as platform;

export 'package:airpatch/src/api.dart';

/// Loads the current patch. Call before `runApp`.
Future<AirPatch> initializeAirPatch(AirPatchConfig config) =>
    platform.openAirPatch(config);
