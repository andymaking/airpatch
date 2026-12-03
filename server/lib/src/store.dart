import 'package:airpatch_server/src/security.dart';
import 'package:sqlite3/sqlite3.dart';

typedef User = ({
  int id,
  String email,
  String passwordHash,
  int planId,
  bool isAdmin,
});
typedef Plan = ({int id, String name, int maxApps, int maxMb, bool active});
typedef Session = ({User user, String csrf});
typedef ApiKey = ({int id, int userId, String prefix, int? lifetimeSlot});
typedef HostedApp = ({String appId, int userId, String owner, bool disabled});

const _schema = '''
CREATE TABLE IF NOT EXISTS plans(
  id INTEGER PRIMARY KEY, name TEXT NOT NULL UNIQUE,
  max_apps INTEGER NOT NULL, max_mb INTEGER NOT NULL,
  active INTEGER NOT NULL DEFAULT 1);
CREATE TABLE IF NOT EXISTS users(
  id INTEGER PRIMARY KEY, email TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL, plan_id INTEGER NOT NULL DEFAULT 1,
  is_admin INTEGER NOT NULL DEFAULT 0);
CREATE TABLE IF NOT EXISTS sessions(
  token_hash TEXT PRIMARY KEY, user_id INTEGER NOT NULL,
  csrf TEXT NOT NULL, expires INTEGER NOT NULL);
CREATE TABLE IF NOT EXISTS api_keys(
  id INTEGER PRIMARY KEY, user_id INTEGER NOT NULL,
  key_hash TEXT NOT NULL UNIQUE, prefix TEXT NOT NULL,
  lifetime_slot INTEGER UNIQUE);
CREATE TABLE IF NOT EXISTS apps(
  app_id TEXT PRIMARY KEY, user_id INTEGER NOT NULL,
  disabled INTEGER NOT NULL DEFAULT 0);
''';

/// All database access. Every query is parameterized.
class Store {
  Store(String path) : _db = sqlite3.open(path) {
    _db.execute(_schema);
    if (_db.select('SELECT 1 FROM plans').isEmpty) {
      for (final (name, apps, mb) in [
        ('Free', 1, 100),
        ('Starter', 3, 2048),
        ('Pro', 10, 20480),
      ]) {
        addPlan(name, apps, mb);
      }
    }
  }

  final Database _db;

  void close() => _db.close();

  Plan _plan(Row r) => (
    id: r['id'] as int,
    name: r['name'] as String,
    maxApps: r['max_apps'] as int,
    maxMb: r['max_mb'] as int,
    active: r['active'] == 1,
  );

  List<Plan> plans({bool activeOnly = false}) => [
    for (final r in _db.select('SELECT * FROM plans ORDER BY id'))
      if (!activeOnly || r['active'] == 1) _plan(r),
  ];

  Plan plan(int id) =>
      _plan(_db.select('SELECT * FROM plans WHERE id = ?', [id]).first);

  void addPlan(String name, int maxApps, int maxMb) => _db.execute(
    'INSERT OR IGNORE INTO plans(name, max_apps, max_mb) VALUES(?, ?, ?)',
    [name, maxApps, maxMb],
  );

  void togglePlan(int id) =>
      // The default package (1) must always be available.
      _db.execute(
        'UPDATE plans SET active = 1 - active WHERE id = ? AND id <> 1',
        [id],
      );

  User _user(Row r) => (
    id: r['id'] as int,
    email: r['email'] as String,
    passwordHash: r['password_hash'] as String,
    planId: r['plan_id'] as int,
    isAdmin: r['is_admin'] == 1,
  );

  User? userByEmail(String email) => _db
      .select('SELECT * FROM users WHERE email = ?', [email])
      .map(_user)
      .firstOrNull;

  List<User> users() => [
    ..._db.select('SELECT * FROM users ORDER BY id').map(_user),
  ];

  int addUser(String email, String passwordHash) {
    _db.execute('INSERT INTO users(email, password_hash) VALUES(?, ?)', [
      email,
      passwordHash,
    ]);
    return _db.lastInsertRowId;
  }

  void saveAdmin(String email, String passwordHash) => _db.execute(
    'INSERT INTO users(email, password_hash, is_admin) VALUES(?, ?, 1) '
    'ON CONFLICT(email) DO UPDATE SET password_hash = excluded.password_hash, '
    'is_admin = 1',
    [email, passwordHash],
  );

  void setPlan(int userId, int planId) => _db.execute(
    'UPDATE users SET plan_id = ? WHERE id = ?',
    [planId, userId],
  );

  /// Returns the cookie token; only its digest is stored.
  String startSession(int userId) {
    final token = randomToken();
    final expires = DateTime.now().add(const Duration(days: 7));
    _db.execute('DELETE FROM sessions WHERE expires < ?', [
      DateTime.now().millisecondsSinceEpoch,
    ]);
    _db.execute('INSERT INTO sessions VALUES(?, ?, ?, ?)', [
      digest(token),
      userId,
      randomToken(),
      expires.millisecondsSinceEpoch,
    ]);
    return token;
  }

  Session? session(String token) => _db
      .select(
        'SELECT u.*, s.csrf FROM sessions s JOIN users u ON u.id = s.user_id '
        'WHERE s.token_hash = ? AND s.expires > ?',
        [digest(token), DateTime.now().millisecondsSinceEpoch],
      )
      .map((r) => (user: _user(r), csrf: r['csrf'] as String))
      .firstOrNull;

  void endSession(String token) =>
      _db.execute('DELETE FROM sessions WHERE token_hash = ?', [digest(token)]);

  ApiKey _key(Row r) => (
    id: r['id'] as int,
    userId: r['user_id'] as int,
    prefix: r['prefix'] as String,
    lifetimeSlot: r['lifetime_slot'] as int?,
  );

  List<ApiKey> keys(int userId) => [
    ..._db
        .select('SELECT * FROM api_keys WHERE user_id = ?', [userId])
        .map(_key),
  ];

  ApiKey? findKey(String key) => _db
      .select('SELECT * FROM api_keys WHERE key_hash = ?', [digest(key)])
      .map(_key)
      .firstOrNull;

  ApiKey? lifetimeKey(int slot) => _db
      .select('SELECT * FROM api_keys WHERE lifetime_slot = ?', [slot])
      .map(_key)
      .firstOrNull;

  /// Creates a key and returns it. It cannot be read again.
  String addKey(int userId, {int? lifetimeSlot}) {
    final kind = lifetimeSlot == null ? 'live' : 'life';
    final key = 'ap_${kind}_${randomToken()}';
    if (lifetimeSlot != null) releaseSlot(lifetimeSlot);
    _db.execute(
      'INSERT INTO api_keys(user_id, key_hash, prefix, lifetime_slot) '
      'VALUES(?, ?, ?, ?)',
      [userId, digest(key), key.substring(0, 12), lifetimeSlot],
    );
    return key;
  }

  void revokeKey(int userId, int keyId) => _db.execute(
    // Lifetime keys are released only by an admin.
    'DELETE FROM api_keys WHERE id = ? AND user_id = ? '
    'AND lifetime_slot IS NULL',
    [keyId, userId],
  );

  void releaseSlot(int slot) =>
      _db.execute('DELETE FROM api_keys WHERE lifetime_slot = ?', [slot]);

  List<HostedApp> apps() => [
    for (final r in _db.select(
      'SELECT a.*, u.email FROM apps a JOIN users u ON u.id = a.user_id '
      'ORDER BY a.app_id',
    ))
      (
        appId: r['app_id'] as String,
        userId: r['user_id'] as int,
        owner: r['email'] as String,
        disabled: r['disabled'] == 1,
      ),
  ];

  HostedApp? app(String appId) =>
      apps().where((a) => a.appId == appId).firstOrNull;

  void addApp(String appId, int userId) => _db.execute(
    'INSERT INTO apps(app_id, user_id) VALUES(?, ?)',
    [appId, userId],
  );

  void toggleApp(String appId) => _db.execute(
    'UPDATE apps SET disabled = 1 - disabled WHERE app_id = ?',
    [appId],
  );
}
