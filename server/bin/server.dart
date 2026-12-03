import 'dart:io';

import 'package:airpatch_server/airpatch_server.dart';
import 'package:shelf/shelf_io.dart' as io;

/// Configured only through environment variables; see `.env.example`.
Future<void> main() async {
  final env = Platform.environment;
  final domain = env['AIRPATCH_DOMAIN'] ?? 'localhost';
  final port = int.parse(env['PORT'] ?? '8080');
  final local = domain == 'localhost';
  final server = await AirPatchServer.open(
    ServerConfig(
      domain: domain,
      dataDir: Directory(env['AIRPATCH_DATA'] ?? 'data'),
      lifetimePasswords: [
        env['AIRPATCH_LIFETIME_PASSWORD_1'] ?? '',
        env['AIRPATCH_LIFETIME_PASSWORD_2'] ?? '',
      ],
      adminEmail: env['AIRPATCH_ADMIN_EMAIL'] ?? '',
      adminPassword: env['AIRPATCH_ADMIN_PASSWORD'] ?? '',
      publicUrl: local ? 'http://localhost:$port' : 'https://$domain',
      secureCookies: !local,
    ),
  );
  // Listens on loopback: put a TLS reverse proxy in front for production.
  await io.serve(server.handler, InternetAddress.loopbackIPv4, port);
  stdout.writeln('Site  http://$domain:$port');
  stdout.writeln('Admin http://admin.$domain:$port');
}
