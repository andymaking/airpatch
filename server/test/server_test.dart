import 'dart:convert';
import 'dart:io';

import 'package:airpatch_cli/airpatch_cli.dart';
import 'package:airpatch_protocol/airpatch_protocol.dart';
import 'package:airpatch_server/airpatch_server.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as io;
import 'package:test/test.dart';

/// A minimal browser: keeps cookies and the CSRF token for one host.
class Browser {
  Browser(this.handler, this.host);
  final Handler handler;
  final String host;
  String cookie = '';

  Future<(int, String)> send(
    String method,
    String path, [
    Map<String, String>? form,
    Map<String, String> headers = const {},
  ]) async {
    final response = await handler(
      Request(
        method,
        Uri.parse('http://$host$path'),
        headers: {
          'host': host,
          if (cookie.isNotEmpty) 'cookie': cookie,
          if (form != null) 'content-type': 'application/x-www-form-urlencoded',
          ...headers,
        },
        body: form == null ? null : Uri(queryParameters: form).query,
      ),
    );
    final set = response.headers['set-cookie'];
    if (set != null) cookie = set.split(';').first;
    return (response.statusCode, await response.readAsString());
  }

  Future<String> page(String path) async => (await send('GET', path)).$2;

  Future<(int, String)> post(String path, Map<String, String> form) async {
    final match = RegExp(r'name="csrf" value="([^"]+)"')
        .firstMatch(await page('/'));
    return send('POST', path, {...form, 'csrf': ?match?.group(1)});
  }

  Future<void> signUp(String email) =>
      send('POST', '/signup', {'email': email, 'password': 'long-password-1'});
}

String? keyIn(String html) =>
    RegExp(r'ap_(live|life)_[A-Za-z0-9_-]{20,}').firstMatch(html)?.group(0);

void main() {
  late Directory tmp;
  late AirPatchServer server;
  late Browser user;
  late Browser admin;

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('airpatch_server');
    server = await AirPatchServer.open(
      ServerConfig(
        domain: 'airpatch.test',
        dataDir: tmp,
        lifetimePasswords: const ['first-secret', 'second-secret'],
        adminEmail: 'boss@airpatch.test',
        adminPassword: 'admin-password-1',
        hashIterations: 1000,
      ),
    );
    user = Browser(server.handler, 'airpatch.test');
    admin = Browser(server.handler, 'admin.airpatch.test');
  });

  tearDown(() {
    server.close();
    tmp.deleteSync(recursive: true);
  });

  Future<void> adminSignIn() => admin.send('POST', '/login', {
    'email': 'boss@airpatch.test',
    'password': 'admin-password-1',
  });

  Future<String> newKey(Browser browser) async =>
      keyIn((await browser.post('/keys', {})).$2)!;

  Future<int> put(String path, List<int> body, String key) async =>
      (await server.handler(
        Request(
          'PUT',
          Uri.parse('http://airpatch.test$path'),
          headers: {'host': 'airpatch.test', 'authorization': 'Bearer $key'},
          body: body,
        ),
      )).statusCode;

  test('home page lists the free packages', () async {
    final html = await user.page('/');
    for (final name in ['Free', 'Starter', 'Pro']) {
      expect(html, contains(name));
    }
  });

  test('unknown hosts get nothing', () async {
    final other = Browser(server.handler, 'evil.example');
    expect((await other.send('GET', '/')).$1, 404);
  });

  test('sign up, choose a package, create a key shown once', () async {
    await user.signUp('a@b.co');
    await user.post('/package', {'plan': '2'});
    expect(await user.page('/'), contains('Current package: Starter'));
    final key = await newKey(user);
    expect(key, startsWith('ap_live_'));
    expect(await user.page('/'), isNot(contains(key)));
  });

  test('weak passwords and duplicate emails are refused', () async {
    final short = await user.send('POST', '/signup', {
      'email': 'a@b.co',
      'password': 'short',
    });
    expect(short.$1, 400);
    await user.signUp('a@b.co');
    final again = await Browser(server.handler, 'airpatch.test').send(
      'POST',
      '/signup',
      {'email': 'A@b.co', 'password': 'long-password-2'},
    );
    expect(again.$1, 400);
  });

  test('forms need the CSRF token and a matching origin', () async {
    await user.signUp('a@b.co');
    expect((await user.send('POST', '/keys', {})).$1, 403);
    final cross = await user.send(
      'POST',
      '/login',
      {'email': 'a@b.co', 'password': 'long-password-1'},
      {'origin': 'https://evil.example'},
    );
    expect(cross.$1, 403);
  });

  test('user text is escaped', () async {
    await user.signUp('<script>@b.co');
    final html = await user.page('/');
    expect(html, contains('&lt;script&gt;'));
    expect(html, isNot(contains('<script>')));
  });

  test('a lifetime key needs its password and has one owner', () async {
    await user.signUp('a@b.co');
    expect((await user.post('/lifetime', {'password': 'nope'})).$1, 403);
    final first = await user.post('/lifetime', {'password': 'first-secret'});
    expect(keyIn(first.$2), startsWith('ap_life_'));

    final other = Browser(server.handler, 'airpatch.test');
    await other.signUp('c@d.co');
    expect(
      (await other.post('/lifetime', {'password': 'first-secret'})).$1,
      409,
    );
    final second = await other.post('/lifetime', {'password': 'second-secret'});
    expect(keyIn(second.$2), startsWith('ap_life_'));
  });

  test('lifetime password guessing is limited', () async {
    await user.signUp('a@b.co');
    var status = 0;
    for (var i = 0; i < 8; i++) {
      status = (await user.post('/lifetime', {'password': 'guess$i'})).$1;
    }
    expect(status, 429);
  });

  test('the admin site is separate and admin only', () async {
    await user.signUp('a@b.co');
    expect(await admin.page('/'), contains('Admin sign in'));
    final login = await admin.send('POST', '/login', {
      'email': 'a@b.co',
      'password': 'long-password-1',
    });
    expect(login.$1, 403);
    await adminSignIn();
    expect(await admin.page('/'), contains('a@b.co'));
  });

  test('admin can add and hide packages', () async {
    await adminSignIn();
    await admin.post('/plans', {
      'name': 'Team',
      'maxApps': '5',
      'maxMb': '500',
    });
    expect(await user.page('/'), contains('Team'));
    await admin.post('/plans/toggle', {'plan': '4'});
    expect(await user.page('/'), isNot(contains('Team')));
  });

  test(
    'CLI push hosts a patch that verifies, and admin can block it',
    () async {
      await user.signUp('a@b.co');
      final key = await newKey(user);
      final keys = await generateKeys();
      final content = Directory('${tmp.path}/content')..createSync();
      File('${content.path}/hello.txt').writeAsStringSync('hi');
      final out = Directory('${tmp.path}/out');
      await publishPatch(
        appId: 'shop',
        releaseId: '1.0.0+1',
        channel: 'stable',
        content: content,
        out: out,
        privateKey: keys.privateKey,
      );

      // A real socket, with the test domain sent as the Host header.
      final http = await io.serve(
        (r) => server.handler(r.change(headers: {'host': 'airpatch.test'})),
        'localhost',
        0,
      );
      addTearDown(() => http.close(force: true));
      await pushPatch(
        server: Uri.parse('http://localhost:${http.port}'),
        apiKey: key,
        appId: 'shop',
        releaseId: '1.0.0+1',
        channel: 'stable',
        site: out,
      );

      const latestPath = '/d/shop/1.0.0+1/stable/latest.json';
      final latest = await user.send('GET', latestPath);
      final manifest = await openEnvelope(
        latest.$2,
        publicKey: keys.publicKey,
        appId: 'shop',
        releaseId: '1.0.0+1',
        channel: 'stable',
        newerThan: 0,
      );
      final file = await user.send(
        'GET',
        '/d/shop/files/${manifest.files.single.sha256}',
      );
      expect(file.$2, 'hi');

      // Replaying the same patch number is refused.
      expect(
        await put(
          '/api/v1/apps/shop/releases/1.0.0+1/stable/latest.json',
          utf8.encode(latest.$2),
          key,
        ),
        409,
      );

      await adminSignIn();
      await admin.post('/apps/toggle', {'app': 'shop'});
      expect((await user.send('GET', latestPath)).$1, 404);
    },
  );

  test('uploads are authenticated, owned, hashed and limited', () async {
    await user.signUp('a@b.co');
    final key = await newKey(user);
    final bytes = utf8.encode('data');
    final sha = PatchFile.of('x', bytes).sha256;
    final path = '/api/v1/apps/one/files/$sha';

    expect(await put(path, bytes, 'ap_live_wrong'), 401);
    expect(await put(path, utf8.encode('other'), key), 400);
    expect(await put('/api/v1/apps/.hidden/files/$sha', bytes, key), 404);
    expect(await put(path, bytes, key), 201);
    // The Free package allows one app.
    expect(await put('/api/v1/apps/two/files/$sha', bytes, key), 403);

    final other = Browser(server.handler, 'airpatch.test');
    await other.signUp('c@d.co');
    expect(await put(path, bytes, await newKey(other)), 403);
  });
}
