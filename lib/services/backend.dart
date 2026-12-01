// Server for the shared (multi-device) version of the app. HrStore talks to
// this interface; SupabaseBackend is the real one and tests use a fake.

import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Result of a PIN sign-in: the employee id, or an error. [needsPin] means
/// the account has no PIN yet and the person should create one.
typedef SignInResult = ({String? empId, String? error, bool needsPin});

/// A row change pushed from the server (realtime). [row] is null for a delete,
/// then [id] holds the primary key.
typedef RowChange = ({String table, Map<String, dynamic>? row, String? id});

abstract class Backend {
  /// Company name and active people (id, name, isAdmin, hasPin) for the
  /// sign-in screen.
  Future<Map<String, dynamic>> directory();

  /// The employee of a still-valid saved session, or null.
  Future<String?> restoreSession();

  Future<SignInResult> signIn(String empId, String pin);
  Future<SignInResult> createPin(String empId, String pin);
  Future<String?> changePin(String oldPin, String newPin);
  Future<String?> resetPin(String empId);

  /// First manager and settings of an empty company.
  Future<SignInResult> bootstrap(Map<String, dynamic> employee, Map<String, dynamic> settings, String pin, String setupCode);
  Future<void> signOut();

  Future<DateTime> serverNow();
  Future<List<Map<String, dynamic>>> select(String table, {String? since, String? sinceColumn});
  Future<dynamic> rpc(String fn, [Map<String, dynamic>? params]);
  Future<void> upsert(String table, List<Map<String, dynamic>> rows, {String onConflict = 'id'});
  Future<void> delete(String table, List<String> ids, {String column = 'id'});

  /// Stores a file and returns its reference (`sb:path`).
  Future<String> upload(String path, Uint8List bytes, {String contentType = 'image/jpeg'});
  Future<Uint8List> download(String ref);

  /// Nightly backups (managers only): file names, newest first.
  Future<List<({String name, int bytes})>> listBackups();
  Future<Uint8List> downloadBackup(String name);

  /// Makes a backup now; returns the file name, or throws [BackendError].
  Future<String> runBackup();

  /// Calls [onChange] for every insert, update or delete the signed-in user
  /// is allowed to see. Returns a function that stops listening.
  void Function() listen(void Function(RowChange change) onChange);
}

/// Thrown when the server refuses a change; [message] is shown to the user.
class BackendError implements Exception {
  BackendError(this.message);
  final String message;
  @override
  String toString() => message;
}

class SupabaseBackend implements Backend {
  SupabaseBackend(this.client);
  final SupabaseClient client;

  static const _tables = [
    'employees', 'requests', 'attendance', 'announcements', 'payruns', 'payslips', 'adjustments', 'roster', 'jobs',
    'settings',
  ];
  static const _keys = {'payruns': 'month', 'settings': 'id'};

  String? _empOf(Session? s) => s?.user.userMetadata?['emp_id'] as String?;

  Future<Map<String, dynamic>> _fn(Map<String, dynamic> body) async {
    try {
      final r = await client.functions.invoke('pin-login', body: body);
      return Map<String, dynamic>.from(r.data as Map);
    } on FunctionException catch (e) {
      final d = e.details;
      final msg = d is Map ? (d['error'] ?? '$d') : (d is String && d.isNotEmpty ? _errorOf(d) : 'Ralat pelayan (${e.status})');
      return {'error': msg, 'status': e.status};
    } catch (e) {
      return {'error': 'Tiada sambungan ke pelayan. Semak internet dan cuba lagi.'};
    }
  }

  String _errorOf(String body) {
    try {
      final j = jsonDecode(body);
      if (j is Map && j['error'] != null) return '${j['error']}';
    } catch (_) {}
    return body;
  }

  Future<SignInResult> _session(Map<String, dynamic> r) async {
    if (r['error'] != null) {
      return (empId: null, error: r['error'] == 'needs_pin' ? null : '${r['error']}', needsPin: r['error'] == 'needs_pin');
    }
    await client.auth.setSession(r['refresh_token'] as String);
    return (empId: r['empId'] as String?, error: null, needsPin: false);
  }

  @override
  Future<Map<String, dynamic>> directory() async {
    final r = await client.rpc('login_directory');
    return Map<String, dynamic>.from(r as Map);
  }

  @override
  Future<String?> restoreSession() async {
    final s = client.auth.currentSession;
    if (s == null) return null;
    if (s.isExpired) {
      try {
        final r = await client.auth.refreshSession();
        return _empOf(r.session);
      } catch (_) {
        return null;
      }
    }
    return _empOf(s);
  }

  @override
  Future<SignInResult> signIn(String empId, String pin) async =>
      _session(await _fn({'action': 'login', 'empId': empId, 'pin': pin}));

  @override
  Future<SignInResult> createPin(String empId, String pin) async =>
      _session(await _fn({'action': 'create', 'empId': empId, 'pin': pin}));

  @override
  Future<String?> changePin(String oldPin, String newPin) async =>
      (await _fn({'action': 'change', 'oldPin': oldPin, 'newPin': newPin}))['error'] as String?;

  @override
  Future<String?> resetPin(String empId) async => (await _fn({'action': 'reset', 'empId': empId}))['error'] as String?;

  @override
  Future<SignInResult> bootstrap(
          Map<String, dynamic> employee, Map<String, dynamic> settings, String pin, String setupCode) async =>
      _session(await _fn(
          {'action': 'bootstrap', 'employee': employee, 'settings': settings, 'pin': pin, 'setupCode': setupCode}));

  @override
  Future<void> signOut() async {
    try {
      await client.auth.signOut();
    } catch (_) {}
  }

  @override
  Future<DateTime> serverNow() async => DateTime.parse(await client.rpc('server_now') as String).toLocal();

  @override
  Future<List<Map<String, dynamic>>> select(String table, {String? since, String? sinceColumn}) async {
    final out = <Map<String, dynamic>>[];
    const page = 1000;
    for (var from = 0;; from += page) {
      var q = client.from(table).select();
      if (since != null && sinceColumn != null) q = q.gte(sinceColumn, since);
      final rows = await q.range(from, from + page - 1);
      out.addAll(rows.map((r) => Map<String, dynamic>.from(r)));
      if (rows.length < page) break;
    }
    return out;
  }

  @override
  Future<dynamic> rpc(String fn, [Map<String, dynamic>? params]) => client.rpc(fn, params: params);

  @override
  Future<void> upsert(String table, List<Map<String, dynamic>> rows, {String onConflict = 'id'}) async {
    if (rows.isEmpty) return;
    try {
      await client.from(table).upsert(rows, onConflict: onConflict);
    } on PostgrestException catch (e) {
      throw BackendError(e.message);
    }
  }

  @override
  Future<void> delete(String table, List<String> ids, {String column = 'id'}) async {
    if (ids.isEmpty) return;
    try {
      await client.from(table).delete().inFilter(column, ids);
    } on PostgrestException catch (e) {
      throw BackendError(e.message);
    }
  }

  @override
  Future<String> upload(String path, Uint8List bytes, {String contentType = 'image/jpeg'}) async {
    await client.storage.from('files').uploadBinary(path, bytes,
        fileOptions: FileOptions(contentType: contentType, upsert: true));
    return 'sb:$path';
  }

  @override
  Future<Uint8List> download(String ref) => client.storage.from('files').download(ref.replaceFirst('sb:', ''));

  @override
  Future<List<({String name, int bytes})>> listBackups() async {
    final files = await client.storage.from('backups').list(
        searchOptions: const SearchOptions(limit: 100, sortBy: SortBy(column: 'name', order: 'desc')));
    return [
      for (final f in files)
        if (f.name.endsWith('.json.gz')) (name: f.name, bytes: (f.metadata?['size'] as num?)?.toInt() ?? 0),
    ];
  }

  @override
  Future<Uint8List> downloadBackup(String name) => client.storage.from('backups').download(name);

  @override
  Future<String> runBackup() async {
    try {
      final r = await client.functions.invoke('backup', body: {});
      return '${(r.data as Map)['file']}';
    } on FunctionException catch (e) {
      final d = e.details;
      throw BackendError(d is Map ? '${d['error']}' : 'Sandaran gagal (${e.status})');
    }
  }

  @override
  void Function() listen(void Function(RowChange change) onChange) {
    final ch = client.channel('hr-changes');
    for (final t in _tables) {
      ch.onPostgresChanges(
        event: PostgresChangeEvent.all,
        schema: 'public',
        table: t,
        callback: (p) {
          final key = _keys[t] ?? 'id';
          if (p.eventType == PostgresChangeEvent.delete) {
            onChange((table: t, row: null, id: '${p.oldRecord[key]}'));
          } else {
            onChange((table: t, row: p.newRecord, id: '${p.newRecord[key]}'));
          }
        },
      );
    }
    ch.subscribe();
    return () => client.removeChannel(ch);
  }
}
