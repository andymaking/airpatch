import 'dart:io';

import 'package:airpatch_server/src/admin.dart';
import 'package:airpatch_server/src/hosting.dart';
import 'package:airpatch_server/src/security.dart';
import 'package:airpatch_server/src/site.dart';
import 'package:airpatch_server/src/store.dart';
import 'package:airpatch_server/src/web.dart';
import 'package:shelf/shelf.dart';

class ServerConfig {
  const ServerConfig({
    required this.domain,
    required this.dataDir,
    required this.lifetimePasswords,
    required this.adminEmail,
    required this.adminPassword,
    this.publicUrl = '',
    this.secureCookies = true,
    this.hashIterations = 600000,
  });

  /// Main site host without a port; the admin site is `admin.<domain>`.
  final String domain;
  final Directory dataDir;
  final List<String> lifetimePasswords;
  final String adminEmail;
  final String adminPassword;

  /// Shown to users, for example `https://airpatch.dev`.
  final String publicUrl;

  /// Turn off only for local http testing.
  final bool secureCookies;
  final int hashIterations;
}

class AirPatchServer {
  AirPatchServer._(this.config, this.store, this._dummyHash) {
    hosting = Hosting(store, Directory('${config.dataDir.path}/hosted'));
    _site = Site(this);
    _admin = Admin(this);
  }

  static Future<AirPatchServer> open(ServerConfig config) async {
    config.dataDir.createSync(recursive: true);
    final store = Store('${config.dataDir.path}/airpatch.db');
    if (config.adminEmail.isNotEmpty && config.adminPassword.isNotEmpty) {
      if (config.adminPassword.length < 12) {
        throw ArgumentError('The admin password needs 12 characters or more');
      }
      store.saveAdmin(
        config.adminEmail.toLowerCase(),
        await hashPassword(config.adminPassword, config.hashIterations),
      );
    }
    return AirPatchServer._(
      config,
      store,
      await hashPassword(randomToken(), config.hashIterations),
    );
  }

  final ServerConfig config;
  final Store store;
  final String _dummyHash;
  late final Hosting hosting;
  late final Site _site;
  late final Admin _admin;

  void close() => store.close();

  String cookie(String token) =>
      sessionCookie(token, secure: config.secureCookies);

  Future<User?> authenticate(String email, String password) async {
    final user = store.userByEmail(email);
    // Hash even for unknown emails, so timing does not reveal accounts.
    final ok = await checkPassword(password, user?.passwordHash ?? _dummyHash);
    return ok ? user : null;
  }

  Future<Response> handler(Request request) async {
    Response response;
    try {
      response = await _route(request);
    } on Refused catch (refused) {
      response = page(
        'Request refused',
        '<p>${esc(refused.message)}</p><p><a href="/">Back</a></p>',
        status: refused.status,
      );
    } on FormatException {
      response = page('Bad request', '', status: 400);
    } on Object catch (error, stack) {
      // Log the detail; tell the caller nothing about internals.
      stderr.writeln('$error\n$stack');
      response = page('Something went wrong', '', status: 500);
    }
    return response.change(
      headers: {
        'x-content-type-options': 'nosniff',
        'x-frame-options': 'DENY',
        'referrer-policy': 'same-origin',
        'content-security-policy':
            "default-src 'none'; style-src 'unsafe-inline'; "
            "form-action 'self'; frame-ancestors 'none'",
        if (!response.headers.containsKey('cache-control'))
          'cache-control': 'no-store',
        if (config.secureCookies)
          'strict-transport-security': 'max-age=31536000',
      },
    );
  }

  Future<Response> _route(Request request) async {
    final host = (request.headers['host'] ?? '').split(':').first.toLowerCase();
    if (host == 'admin.${config.domain}') return _admin.handle(request);
    if (host != config.domain) throw const Refused(404, 'Not found');
    final path = request.url.pathSegments;
    if (path.firstOrNull == 'd') {
      return hosting.download(request, path.sublist(1));
    }
    if (path.length > 2 && path[0] == 'api' && path[1] == 'v1') {
      return hosting.upload(request, path.sublist(2));
    }
    return _site.handle(request);
  }
}
