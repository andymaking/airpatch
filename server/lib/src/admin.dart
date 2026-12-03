import 'package:airpatch_server/src/app.dart';
import 'package:airpatch_server/src/security.dart';
import 'package:airpatch_server/src/store.dart';
import 'package:airpatch_server/src/web.dart';
import 'package:shelf/shelf.dart';

/// The `admin.` subdomain: packages, hosted apps, users and lifetime keys.
class Admin {
  Admin(this.server);
  final AirPatchServer server;

  Store get _store => server.store;

  final _logins = RateLimiter(5, const Duration(minutes: 15));

  Future<Response> handle(Request request) async {
    final token = sessionToken(request);
    var session = token == null ? null : _store.session(token);
    if (session != null && !session.user.isAdmin) session = null;
    final path = request.url.path;

    if (request.method == 'GET' && path.isEmpty) {
      return session == null ? _signInPage() : _dashboard(session);
    }
    if (request.method != 'POST') throw const Refused(404, 'Not found');
    final data = await readForm(request);
    if (path == 'login') return _logIn(request, data);

    if (session == null) throw const Refused(401, 'Sign in first');
    checkCsrf(session, data);
    int number(String name) =>
        int.tryParse(data[name] ?? '') ??
        (throw Refused(400, '$name must be a number'));
    switch (path) {
      case 'logout':
        _store.endSession(token!);
        return redirect('/', cookie: server.cookie(''));
      case 'plans':
        final name = (data['name'] ?? '').trim();
        final apps = number('maxApps');
        final mb = number('maxMb');
        if (name.isEmpty || name.length > 40 || apps < 1 || mb < 1) {
          throw const Refused(400, 'Invalid package');
        }
        _store.addPlan(name, apps, mb);
      case 'plans/toggle':
        _store.togglePlan(number('plan'));
      case 'apps/toggle':
        _store.toggleApp(data['app'] ?? '');
      case 'lifetime/release':
        _store.releaseSlot(number('slot'));
      default:
        throw const Refused(404, 'Not found');
    }
    return redirect('/');
  }

  Future<Response> _logIn(Request request, Map<String, String> data) async {
    if (!_logins.allow('ip:${clientAddress(request)}')) {
      throw const Refused(429, 'Too many attempts. Try again later.');
    }
    final email = (data['email'] ?? '').trim().toLowerCase();
    final user = await server.authenticate(email, data['password'] ?? '');
    if (user == null || !user.isAdmin) {
      throw const Refused(403, 'Wrong email or password');
    }
    return redirect('/', cookie: server.cookie(_store.startSession(user.id)));
  }

  Response _signInPage() => page(
    'Admin sign in',
    form(
      '/login',
      field('email', 'Email', type: 'email') +
          field('password', 'Password', type: 'password'),
      button: 'Sign in',
    ),
  );

  String _table(String title, List<String> head, Iterable<List<String>> rows) =>
      '<section><h2>$title</h2><div class="scroll"><table><tr>'
      '${head.map((h) => '<th>$h</th>').join()}</tr>'
      '${rows.map((r) => '<tr>${r.map((c) => '<td>$c</td>').join()}</tr>').join()}'
      '</table></div></section>';

  Response _dashboard(Session session) {
    final csrf = session.csrf;
    String action(String path, String name, Object value, String label) =>
        form(path, hidden(name, value), csrf: csrf, button: label);

    final plans = _table(
      'Packages',
      ['Name', 'Apps', 'MB', 'Status', ''],
      _store.plans().map(
        (p) => [
          esc(p.name),
          '${p.maxApps}',
          '${p.maxMb}',
          p.active ? 'Shown' : 'Hidden',
          p.id == 1
              ? 'Default'
              : action(
                  '/plans/toggle',
                  'plan',
                  p.id,
                  p.active ? 'Hide' : 'Show',
                ),
        ],
      ),
    );
    final addPlan = form(
      '/plans',
      field('name', 'Name') +
          field('maxApps', 'Apps', type: 'number') +
          field('maxMb', 'MB', type: 'number'),
      csrf: csrf,
      button: 'Add package',
    );
    final apps = _table(
      'Hosted apps',
      ['App', 'Owner', 'Storage', 'Status', ''],
      _store.apps().map(
        (a) => [
          esc(a.appId),
          esc(a.owner),
          '${(server.hosting.bytesUsed(a.appId) / 1024).ceil()} KB',
          a.disabled ? 'Blocked' : 'Live',
          action(
            '/apps/toggle',
            'app',
            a.appId,
            a.disabled ? 'Unblock' : 'Block',
          ),
        ],
      ),
    );
    final users = _store.users();
    String email(int? id) =>
        users.where((u) => u.id == id).map((u) => esc(u.email)).firstOrNull ??
        'Unclaimed';
    final lifetime = _table(
      'Lifetime keys',
      ['Slot', 'Owner', ''],
      [1, 2].map((slot) {
        final key = _store.lifetimeKey(slot);
        return [
          '$slot',
          email(key?.userId),
          key == null
              ? ''
              : action('/lifetime/release', 'slot', slot, 'Revoke'),
        ];
      }),
    );
    final accounts = _table('Users', [
      'Email',
      'Package',
    ], users.map((u) => [esc(u.email), esc(_store.plan(u.planId).name)]));
    return page(
      'AirPatch admin',
      '${form('/logout', '', csrf: csrf, button: 'Sign out')}'
          '$plans$addPlan$apps$lifetime$accounts',
    );
  }
}
