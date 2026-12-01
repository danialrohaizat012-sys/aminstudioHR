part of 'store.dart';

// Shared (online) mode: data lives in Supabase and every phone sees the same
// company. The store keeps working on its in-memory lists exactly as in the
// demo; after each change it compares those lists with what the server last
// had and sends only the rows that changed. Changes from other phones arrive
// through realtime and are pulled in.

const _deviceKey = 'pejabat_hr_device_v1';

extension _Rows on HrStore {
  /// Server rows the in-memory data maps to, per table, keyed by primary key.
  Map<String, Map<String, Map<String, dynamic>>> _rows() {
    Map<String, dynamic> emp(Employee e) {
      final j = e.toJson()
        ..remove('pinHash')
        ..remove('pinSalt');
      return {'id': e.id, 'name': e.name, 'is_admin': e.isAdmin, 'active': e.active, 'branch_id': e.branchId, 'data': j};
    }

    return {
      'settings': {'1': {'id': 1, 'data': settings.toJson()}},
      'employees': {for (final e in employees) e.id: emp(e)},
      'payruns': {
        for (final p in payruns) p.month: {'month': p.month, 'data': {'month': p.month, 'createdAt': p.createdAt.toIso8601String()}},
      },
      'payslips': {
        for (final p in payruns)
          for (final l in p.lines)
            '${p.month}_${l.empId}': {'id': '${p.month}_${l.empId}', 'month': p.month, 'emp_id': l.empId, 'data': l.toJson()},
      },
      'requests': {
        for (final r in requests)
          r.id: {'id': r.id, 'emp_id': r.empId, 'kind': r.kind.name, 'status': r.status.name, 'data': r.toJson()},
      },
      'attendance': {
        for (final a in attendance.values) a.key: {'id': a.key, 'emp_id': a.empId, 'date': a.date, 'data': a.toJson()},
      },
      'announcements': {for (final a in announcements) a.id: {'id': a.id, 'branch_id': a.branchId, 'data': a.toJson()}},
      'adjustments': {for (final e in adjustments.entries) e.key: {'id': e.key, 'data': e.value.toJson()}},
      'roster': {
        for (final e in roster.entries)
          e.key: {'id': e.key, 'emp_id': e.key.substring(0, e.key.lastIndexOf('_')), 'shift': e.value},
      },
      'jobs': {for (final j in jobs) j.id: {'id': j.id, 'staff': j.staff.keys.toList(), 'data': j.toJson()}},
      'audit': {for (final a in audit) _auditId(a): {'id': _auditId(a), 'at': a.at.toUtc().toIso8601String(), 'data': a.toJson()}},
    };
  }

  String _auditId(AuditEntry a) => '${a.at.microsecondsSinceEpoch}_${(a.by + a.action + a.detail).hashCode.toUnsigned(32)}';
}

/// Order in which tables are sent: parents before children.
const _pushOrder = [
  'settings', 'employees', 'payruns', 'payslips', 'requests', 'attendance', 'announcements', 'adjustments', 'roster',
  'jobs', 'audit',
];
const _keyColumn = {'payruns': 'month', 'settings': 'id'};

extension HrStoreOnline on HrStore {
  bool get online => backend != null;

  // ------------------------------------------------------------ loading
  Future<void> _loadOnline() async {
    await _loadDevice();
    isDemo = false;
    try {
      final empId = await backend!.restoreSession();
      final since = signedInAt == null ? null : DateTime.tryParse(signedInAt!);
      if (empId != null && since != null && DateTime.now().difference(since).inHours < HrStore.sessionHours) {
        currentUserId = empId;
        await _afterSignIn();
      } else {
        if (empId != null) await backend!.signOut();
        currentUserId = null;
        await _loadDirectory();
      }
    } catch (e) {
      loadError = 'Tidak dapat berhubung dengan pelayan. Semak internet dan muat semula. ($e)';
    }
  }

  /// Names for the sign-in screen.
  Future<void> _loadDirectory() async {
    final d = await backend!.directory();
    settings = CompanySettings(name: '${d['company'] ?? ''}');
    _hasPin.clear();
    employees = [
      for (final p in (d['people'] as List? ?? []))
        Employee(id: p['id'], name: p['name'], isAdmin: p['isAdmin'] == true, joinDate: DateTime(2000)),
    ];
    for (final p in (d['people'] as List? ?? [])) {
      if (p['hasPin'] == true) _hasPin.add(p['id'] as String);
    }
    requests = [];
    attendance = {};
    announcements = [];
    payruns = [];
    audit = [];
    adjustments = {};
    roster = {};
    jobs = [];
    _synced.clear();
  }

  /// No manager yet on the server (staff may already be entered): the sign-in
  /// screen offers to set up the company.
  bool get companyEmpty => online && currentUserId == null && !employees.any((e) => e.isAdmin) && loadError == null;

  Future<void> _afterSignIn() async {
    try {
      final server = await backend!.serverNow();
      serverOffset = server.toUtc().difference(DateTime.now().toUtc());
    } catch (_) {
      serverOffset = Duration.zero;
    }
    await _pull();
    _unlisten?.call();
    _unlisten = backend!.listen((_) => _schedulePull());
  }

  void _schedulePull() {
    _pullTimer?.cancel();
    _pullTimer = Timer(const Duration(milliseconds: 600), () async {
      await _pushing;
      await _pull();
    });
  }

  /// Replace in-memory data with what the server allows this user to see.
  Future<void> _pull() async {
    final b = backend!;
    final version = _localVersion;
    final today = now;
    final attSince = ymd(DateTime(today.year, today.month - 3, 1));
    final auditSince = DateTime(today.year, today.month - 4, 1).toUtc().toIso8601String();
    final results = await Future.wait([
      b.rpc('staff_directory'), // 0
      b.select('requests'), // 1
      b.select('attendance', since: attSince, sinceColumn: 'date'), // 2
      b.select('announcements'), // 3
      b.select('payruns'), // 4
      b.select('payslips'), // 5
      b.select('adjustments'), // 6
      b.select('roster', since: null), // 7
      b.select('jobs'), // 8
      b.select('settings'), // 9
      b.select('audit', since: auditSince, sinceColumn: 'at'), // 10
      b.rpc('team_leave'), // 11
    ]);
    // Something changed on this phone while we were fetching: the fetched
    // data does not include it. Send it first, then fetch again.
    if (version != _localVersion) {
      _schedulePull();
      return;
    }
    List<Map<String, dynamic>> rows(int i) => (results[i] as List).map((x) => Map<String, dynamic>.from(x as Map)).toList();
    Map<String, dynamic> data(Map<String, dynamic> r) => Map<String, dynamic>.from(r['data'] as Map);

    employees = [
      for (final j in (results[0] as List))
        Employee.fromJson({'joinDate': DateTime(2000).toIso8601String(), ...Map<String, dynamic>.from(j as Map)}),
    ];
    final s = rows(9);
    if (s.isNotEmpty) settings = CompanySettings.fromJson(data(s.first));
    requests = [for (final r in rows(1)) HrRequest.fromJson(data(r))];
    final own = {for (final r in requests) r.id};
    for (final j in (results[11] as List)) {
      final m = Map<String, dynamic>.from(j as Map);
      if (own.contains(m['id'])) continue;
      requests.add(HrRequest.fromJson({...m, 'createdAt': m['createdAt'] ?? DateTime(2000).toIso8601String()}));
    }
    attendance = {for (final r in rows(2)) r['id'] as String: AttendanceRecord.fromJson(data(r))};
    announcements = [for (final r in rows(3)) Announcement.fromJson(data(r))];
    final lines = <String, List<PayLine>>{};
    for (final r in rows(5)) {
      lines.putIfAbsent(r['month'] as String, () => []).add(PayLine.fromJson(data(r)));
    }
    payruns = [
      for (final r in rows(4))
        PayRun(
          month: r['month'] as String,
          createdAt: DateTime.parse(data(r)['createdAt'] as String),
          lines: (lines[r['month']] ?? [])..sort((a, b) => a.name.compareTo(b.name)),
        ),
    ];
    adjustments = {for (final r in rows(6)) r['id'] as String: PayAdjustment.fromJson(data(r))};
    roster = {for (final r in rows(7)) r['id'] as String: r['shift'] as String};
    jobs = [for (final r in rows(8)) Job.fromJson(data(r))];
    audit = [for (final r in rows(10)) AuditEntry.fromJson(data(r))]..sort((a, b) => b.at.compareTo(a.at));
    if (audit.length > 500) audit.removeRange(500, audit.length);

    _snapshot();
    if (me == null || !me!.active) {
      // Removed or marked as left by a manager while signed in.
      await signOut();
      return;
    }
    _changed();
  }

  /// Remember what the server has, so the next push sends only changes.
  void _snapshot() {
    _synced
      ..clear()
      ..addAll({for (final e in _rows().entries) e.key: {for (final r in e.value.entries) r.key: jsonEncode(r.value)}});
  }

  // ------------------------------------------------------------ pushing
  /// Queue a push of local changes; pushes run one at a time.
  void _queuePush() {
    _pushing = _pushing.then((_) => _push()).catchError((_) {});
  }

  Future<void> _push() async {
    if (currentUserId == null) return;
    final b = backend!;
    final admin = isAdmin;
    final meId = currentUserId;
    try {
      await _uploadImages();
      final all = _rows();
      for (final t in _pushOrder) {
        final cur = all[t]!;
        final old = _synced[t] ?? {};
        var changed = [
          for (final e in cur.entries)
            if (old[e.key] != jsonEncode(e.value)) e.value,
        ];
        var removed = [
          for (final id in old.keys)
            if (!cur.containsKey(id)) id,
        ];
        if (t == 'audit') removed = []; // append-only; only the latest 500 are kept in memory
        if (!admin) {
          // Employees change only their own requests, punches and profile.
          if (t == 'employees') {
            final mine = changed.where((r) => r['id'] == meId).firstOrNull;
            if (mine != null) {
              final d = mine['data'] as Map<String, dynamic>;
              await b.rpc('update_my_profile', {'p_photo': d['photo'], 'p_consent_at': d['consentAt']});
            }
            changed = [];
            removed = [];
          } else if (t == 'requests' || t == 'attendance') {
            changed = changed.where((r) => r['emp_id'] == meId).toList();
            removed = removed.where((id) => t == 'requests' || id.startsWith('${meId}_')).toList();
          } else {
            changed = [];
            removed = [];
          }
        }
        // Reopened payroll: payslips go before their month.
        if (t == 'payruns' && removed.isNotEmpty) {
          await b.delete('payslips', removed, column: 'month');
        }
        await b.upsert(t, changed, onConflict: _keyColumn[t] ?? 'id');
        await b.delete(t, removed, column: _keyColumn[t] ?? 'id');
        // Record what was sent, not the current state: changes made while
        // this push was running go out with the next one.
        _synced[t] = {for (final e in cur.entries) e.key: jsonEncode(e.value)};
      }
      if (syncError != null) {
        syncError = null;
        _changed();
      }
    } catch (e) {
      // Refused or offline: show why and go back to what the server has.
      syncError = e is BackendError ? 'Tidak disimpan: ${e.message}' : 'Tidak disimpan. Semak sambungan internet. ($e)';
      try {
        await _pull();
      } catch (_) {}
      _changed();
    }
  }

  /// Moves photos still held as base64 (just taken) to file storage and keeps
  /// only a reference in the record.
  Future<void> _uploadImages() async {
    final b = backend!;
    bool raw(String? v) => v != null && v.isNotEmpty && !v.startsWith('sb:');
    Future<String> up(String path, String v, {String type = 'image/jpeg'}) async {
      final ref = await b.upload(path, base64Decode(v), contentType: type);
      ImageRefs.remember(ref, base64Decode(v));
      return ref;
    }

    String stamp() => '${now.millisecondsSinceEpoch}';
    for (final a in attendance.values) {
      for (final (m, side) in [(a.inMark, 'in'), (a.outMark, 'out')]) {
        if (m != null && raw(m.photo)) {
          m.photo = await up('${a.empId}/punch/${a.date}-$side-${stamp()}.jpg', m.photo!);
        }
      }
    }
    for (final r in requests) {
      if (raw(r.receipt)) {
        final pdf = isPdfAttachment(r.receipt!);
        r.receipt = await up('${r.empId}/receipt/${r.id}.${pdf ? 'pdf' : 'jpg'}', r.receipt!,
            type: pdf ? 'application/pdf' : _type(r.receipt!));
      }
    }
    for (final e in employees) {
      if (raw(e.photo)) e.photo = await up('${e.id}/profile-${stamp()}.jpg', e.photo!);
    }
    if (raw(settings.stamp)) settings.stamp = await up('company/stamp-${stamp()}.png', settings.stamp!, type: _type(settings.stamp!));
    if (raw(settings.signature)) {
      settings.signature = await up('company/signature-${stamp()}.png', settings.signature!, type: _type(settings.signature!));
    }
  }

  String _type(String b64) => b64.startsWith('iVBOR') ? 'image/png' : 'image/jpeg';

  // ------------------------------------------------------------ device prefs
  Future<void> _loadDevice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_deviceKey);
      if (raw == null) return;
      final j = jsonDecode(raw) as Map<String, dynamic>;
      themeChoice = j['themeChoice'] ?? 'system';
      toursSeen = {...(j['toursSeen'] as List? ?? []).cast<String>()};
      payslipsSeen = {...(j['payslipsSeen'] as List? ?? []).cast<String>()};
      seenUpTo = Map<String, String>.from(j['seenUpTo'] ?? {});
      signedInAt = j['signedInAt'];
    } catch (_) {}
  }

  Future<void> _saveDevice() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          _deviceKey,
          jsonEncode({
            'themeChoice': themeChoice,
            'toursSeen': toursSeen.toList(),
            'payslipsSeen': payslipsSeen.toList(),
            'seenUpTo': seenUpTo,
            'signedInAt': signedInAt,
          }));
    } catch (_) {}
  }

  /// Waits until local changes have been sent to the server.
  Future<void> flush() => _pushing;

  void clearSyncError() {
    syncError = null;
    _changed();
  }

  /// Pull everything again (pull-to-refresh, coming back to the app).
  Future<void> refresh() async {
    if (!online || currentUserId == null) return;
    await _pushing;
    try {
      await _pull();
    } catch (e) {
      syncError = 'Tidak dapat memuat data terkini. ($e)';
      _changed();
    }
  }
}

/// Image bytes for a stored reference: base64 (demo, or not uploaded yet) or
/// a server file (`sb:path`), cached once loaded.
class ImageRefs {
  static Backend? backend;
  static final _bytes = <String, Uint8List>{};
  static final _loading = <String, Future<Uint8List?>>{};

  static void remember(String ref, Uint8List bytes) => _bytes[ref] = bytes;

  /// Bytes if already available without waiting.
  static Uint8List? now(String ref) {
    if (!ref.startsWith('sb:')) {
      try {
        return base64Decode(ref);
      } catch (_) {
        return null;
      }
    }
    return _bytes[ref];
  }

  static Future<Uint8List?> load(String ref) {
    final ready = now(ref);
    if (ready != null) return Future.value(ready);
    if (backend == null) return Future.value(null);
    return _loading[ref] ??= backend!.download(ref).then<Uint8List?>((b) {
      _bytes[ref] = b;
      return b;
    }).catchError((Object _) {
      _loading.remove(ref);
      return null;
    });
  }
}
