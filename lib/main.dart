import 'dart:async';

import 'package:airpatch/airpatch.dart';
import 'package:material_ui/material_ui.dart';

const _publicKey = String.fromEnvironment('AIRPATCH_PUBLIC_KEY');
const _serverUrl = String.fromEnvironment(
  'AIRPATCH_URL',
  defaultValue: 'http://localhost:8787',
);
const _releaseId = String.fromEnvironment(
  'AIRPATCH_RELEASE',
  defaultValue: '1.0.0+1',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  AirPatch? airPatch;
  try {
    airPatch = await initializeAirPatch(
      AirPatchConfig(
        appId: 'demo',
        releaseId: _releaseId,
        publicKey: _publicKey,
        serverUrl: Uri.parse(_serverUrl),
      ),
    );
  } on Exception catch (error) {
    // The updater must never stop the app from starting.
    debugPrint('AirPatch unavailable: $error');
  }
  runApp(DemoApp(airPatch: airPatch));
}

class DemoApp extends StatelessWidget {
  const DemoApp({super.key, this.airPatch});

  final AirPatch? airPatch;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'AirPatch demo',
    home: DemoPage(airPatch: airPatch),
  );
}

class DemoPage extends StatefulWidget {
  const DemoPage({super.key, this.airPatch});

  final AirPatch? airPatch;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  late final Future<String> _message =
      (widget.airPatch?.bundle ?? DefaultAssetBundle.of(context)).loadString(
        'assets/content/message.txt',
      );
  UpdateResult? _result;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // The first frame is up, so this launch counts as successful.
      await widget.airPatch?.markBootSuccessful();
      await _check();
    });
  }

  Future<void> _check() async {
    final result = await widget.airPatch?.checkAndDownload();
    debugPrint(
      'AirPatch demo: patch=${widget.airPatch?.patchNumber} '
      'status=${result?.status.name}',
    );
    if (mounted) setState(() => _result = result);
  }

  String get _status => switch (_result?.status) {
    null => 'Not checked',
    UpdateStatus.upToDate => 'Up to date',
    UpdateStatus.staged => 'Update ready. Restart the app to apply it.',
    UpdateStatus.available => 'A new version is available.',
    UpdateStatus.failed => 'Update check failed',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('AirPatch demo')),
    body: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 16,
        children: [
          FutureBuilder<String>(
            future: _message,
            builder: (context, snapshot) => Text(
              snapshot.data?.trim() ?? '',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
          ),
          Text('Release $_releaseId'),
          Text('Content patch: ${widget.airPatch?.patchNumber ?? 'none'}'),
          Text(_status),
          if (_result?.status == UpdateStatus.available)
            FilledButton(
              onPressed: widget.airPatch?.reload,
              child: const Text('Reload'),
            ),
          OutlinedButton(
            onPressed: () => unawaited(_check()),
            child: const Text('Check for update'),
          ),
        ],
      ),
    ),
  );
}
