import 'package:airpatch_server/src/app.dart';
import 'package:airpatch_server/src/security.dart';
import 'package:airpatch_server/src/store.dart';
import 'package:airpatch_server/src/web.dart';
import 'package:shelf/shelf.dart';

final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// The public website: packages, accounts and API keys.
class Site {
  Site(this.server);
  final AirPatchServer server;

  Store get _store => server.store;

  final _logins = RateLimiter(10, const Duration(minutes: 15));
  final _unlocks = RateLimiter(5, const Duration(minutes: 15));
  // New accounts are free, so also cap guesses across all of them.
  final _allUnlocks = RateLimiter(30, const Duration(hours: 1));

  Future<Response> handle(Request request) async {
    final token = sessionToken(request);
    final session = token == null ? null : _store.session(token);
    final path = request.url.path;

    if (request.method == 'GET' && path.isEmpty) return _home(session);
    if (request.method != 'POST') throw const Refused(404, 'Not found');
    final data = await readForm(request);
    if (path == 'signup') return _signUp(request, data);
    if (path == 'login') return _logIn(request, data);

    if (session == null) throw const Refused(401, 'Sign in first');
    checkCsrf(session, data);
    final user = session.user;
    switch (path) {
      case 'logout':
        _store.endSession(token!);
        return redirect('/', cookie: server.cookie(''));
      case 'package':
        final id = int.tryParse(data['plan'] ?? '');
        if (!_store.plans(activeOnly: true).any((p) => p.id == id)) {
          throw const Refused(400, 'Unknown package');
        }
        _store.setPlan(user.id, id!);
        return redirect('/');
      case 'keys':
        if (_store.keys(user.id).length >= 10) {
          throw const Refused(400, 'Revoke a key first (limit 10)');
        }
        return _showKey(_store.addKey(user.id));
      case 'keys/revoke':
        _store.revokeKey(user.id, int.tryParse(data['key'] ?? '') ?? 0);
        return redirect('/');
      case 'lifetime':
        return _lifetime(request, user, data['password'] ?? '');
    }
    throw const Refused(404, 'Not found');
  }

  Response _showKey(String key) => page(
    'Your API key',
    '<p>Copy it now. It will not be shown again.</p>'
        '<p><code>$key</code></p><p><a href="/">Back</a></p>',
  );

  Response _lifetime(Request request, User user, String password) {
    if (!_unlocks.allow('user:${user.id}') ||
        !_unlocks.allow('ip:${clientAddress(request)}') ||
        !_allUnlocks.allow('all')) {
      throw const Refused(429, 'Too many attempts. Try again later.');
    }
    final given = digest(password);
    var slot = 0;
    for (final (index, expected) in server.config.lifetimePasswords.indexed) {
      if (expected.isNotEmpty && sameText(given, digest(expected))) {
        slot = index + 1;
      }
    }
    if (slot == 0) throw const Refused(403, 'Wrong password');
    final owner = _store.lifetimeKey(slot)?.userId;
    if (owner != null && owner != user.id) {
      throw const Refused(409, 'This lifetime key is already claimed');
    }
    return _showKey(_store.addKey(user.id, lifetimeSlot: slot));
  }

  Future<Response> _signUp(Request request, Map<String, String> data) async {
    if (!_logins.allow('ip:${clientAddress(request)}')) {
      throw const Refused(429, 'Too many attempts. Try again later.');
    }
    final email = (data['email'] ?? '').trim().toLowerCase();
    final password = data['password'] ?? '';
    if (email.length > 200 || !_email.hasMatch(email)) {
      throw const Refused(400, 'Enter a valid email address');
    }
    if (password.length < 12 || password.length > 200) {
      throw const Refused(400, 'Use a password of at least 12 characters');
    }
    final hash = await hashPassword(password, server.config.hashIterations);
    // Checked after the await, so two requests cannot both insert.
    if (_store.userByEmail(email) != null) {
      throw const Refused(400, 'That email cannot be registered');
    }
    return _signedIn(_store.addUser(email, hash));
  }

  Future<Response> _logIn(Request request, Map<String, String> data) async {
    final email = (data['email'] ?? '').trim().toLowerCase();
    if (!_logins.allow('ip:${clientAddress(request)}') ||
        !_logins.allow('email:$email')) {
      throw const Refused(429, 'Too many attempts. Try again later.');
    }
    final user = await server.authenticate(email, data['password'] ?? '');
    if (user == null) throw const Refused(403, 'Wrong email or password');
    return _signedIn(user.id);
  }

  Response _signedIn(int userId) =>
      redirect('/', cookie: server.cookie(_store.startSession(userId)));

  String _packages(Session? session) {
    final cards = _store.plans(activeOnly: true).map((plan) {
      final choose = session == null
          ? ''
          : form(
              '/package',
              hidden('plan', plan.id),
              csrf: session.csrf,
              button: 'Choose',
            );
      return '<div class="card"><h3>${esc(plan.name)}</h3><p>Free for now</p>'
          '<p>${plan.maxApps} apps<br>${plan.maxMb} MB storage</p>$choose</div>';
    }).join();
    return '<section><h2>Packages</h2><div class="cards">$cards</div></section>';
  }

  Response _home(Session? session) {
    const intro =
        '<p>Over-the-air content updates for Flutter on Android, iOS and web.</p>';
    if (session == null) {
      final fields =
          field('email', 'Email', type: 'email') +
          field('password', 'Password', type: 'password');
      return page(
        'AirPatch',
        '$intro${_packages(null)}<section><h2>Create an account</h2>'
            '${form('/signup', fields, button: 'Sign up')}</section>'
            '<section><h2>Sign in</h2>'
            '${form('/login', fields, button: 'Sign in')}</section>',
      );
    }
    final user = session.user;
    final csrf = session.csrf;
    final rows = _store.keys(user.id).map((key) {
      final action = key.lifetimeSlot != null
          ? 'Lifetime'
          : form(
              '/keys/revoke',
              hidden('key', key.id),
              csrf: csrf,
              button: 'Revoke',
            );
      return '<tr><td><code>${esc(key.prefix)}…</code></td><td>$action</td></tr>';
    }).join();
    return page(
      'AirPatch',
      '<p>${esc(user.email)}. Current package: '
          '${esc(_store.plan(user.planId).name)}</p>'
          '${form('/logout', '', csrf: csrf, button: 'Sign out')}'
          '${_packages(session)}'
          '<section><h2>API keys</h2><table>$rows</table>'
          '${form('/keys', '', csrf: csrf, button: 'Create API key')}</section>'
          '<section><h2>Lifetime key</h2>'
          '${form(
            '/lifetime',
            field('password', 'Special password', type: 'password'),
            csrf: csrf,
            button: 'Unlock',
          )}'
          '</section><section><h2>Publish a patch</h2>'
          '<p>Set <code>AIRPATCH_API_KEY</code>, then run '
          '<code>airpatch push</code>. In your app, use '
          '<code>${server.config.publicUrl}/d</code> as the server URL.</p>'
          '</section>',
    );
  }
}
