import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'models.dart';
import 'payroll.dart';
import 'services/backend.dart';
import 'services/pdf_documents.dart' show EaData;

part 'store_sync.dart';

/// Single source of truth for the app. Screens read from it and call its
/// methods; it notifies listeners and persists to the device.
///
/// To move to a real backend, keep these method signatures and replace
/// [_load]/[_save] with API calls.
class HrStore extends ChangeNotifier {
  HrStore({DateTime Function()? clock, this.backend})
      : _clock = clock ?? DateTime.now,
        _fixedClock = clock != null {
    if (backend != null) ImageRefs.backend = backend;
  }

  final bool _fixedClock;

  static const _key = 'pejabat_hr_v1';
  final DateTime Function() _clock;

  /// The shared server (Supabase). Null runs the self-contained demo, with
  /// data kept on this device.
  final Backend? backend;

  /// Server clock minus the phone's (both UTC), so punches use the right
  /// time even when a phone's clock is wrong.
  Duration serverOffset = Duration.zero;

  /// Current time. In the shared version this is Malaysia time (UTC+8) from
  /// the server's clock, whatever the phone's time zone; the server checks
  /// punches against it.
  DateTime get now {
    if (backend == null || _fixedClock) return _clock().add(serverOffset);
    final u = DateTime.now().toUtc().add(serverOffset).add(const Duration(hours: 8));
    return DateTime(u.year, u.month, u.day, u.hour, u.minute, u.second, u.millisecond);
  }

  // Online mode bookkeeping (see store_sync.dart).
  final Map<String, Map<String, String>> _synced = {};
  final Set<String> _hasPin = {};
  int _localVersion = 0; // bumped by every local change (see _pull)
  Future<void> _pushing = Future.value();
  void Function()? _unlisten;
  Timer? _pullTimer;

  /// Why the last change could not be saved on the server, if it failed.
  String? syncError;

  void _changed() => notifyListeners();

  List<Employee> employees = [];
  List<HrRequest> requests = [];
  Map<String, AttendanceRecord> attendance = {};
  List<Announcement> announcements = [];
  List<PayRun> payruns = [];
  CompanySettings settings = CompanySettings();
  List<AuditEntry> audit = [];
  Map<String, int> failedPins = {};
  Map<String, String> lockedUntil = {}; // empId -> ISO time
  Map<String, PayAdjustment> adjustments = {}; // '<yyyy-mm>_<empId>'
  Map<String, String> roster = {}; // '<empId>_<yyyy-mm-dd>' -> shift id, or 'off'
  List<Job> jobs = [];
  Map<String, String> seenUpTo = {}; // empId -> ISO time the employee last opened their requests

  static const maxPinAttempts = 5;
  static const demoPin = '246810';
  static const lockMinutes = 5;

  String? currentUserId;
  String? signedInAt; // ISO time of the last sign-in on this device
  bool loaded = false;

  /// True while the device holds the example company. Resetting or wiping
  /// data from the sign-in screen is only offered then.
  bool isDemo = false;

  /// Set when saved data could not be read; a copy was kept under
  /// [backupKey] instead of being overwritten.
  String? loadError;
  String? backupKey;

  /// Sign-ins on a device last this long, even if the app stays open.
  static const sessionHours = 12;

  /// Appearance on this device: 'system', 'light' or 'dark'.
  String themeChoice = 'system';

  /// Employees who have seen the first-run guide on this device.
  Set<String> toursSeen = {};
  bool get needsTour => me != null && !isAdmin && !toursSeen.contains(me!.id);

  Future<void> markTourSeen() async {
    if (me == null) return;
    toursSeen.add(me!.id);
    await _commit();
  }

  Future<void> setTheme(String choice) async {
    themeChoice = choice;
    await _commit();
  }

  // ---------------------------------------------------------------- session
  Employee? get me => currentUserId == null ? null : employeeById(currentUserId!);
  bool get isAdmin => me?.isAdmin ?? false;

  static String hashPin(String pin, String salt) => sha256.convert(utf8.encode('$salt:$pin')).toString();

  bool needsPin(String empId) => online ? !_hasPin.contains(empId) : employeeById(empId)?.pinHash == null;

  /// Minutes left on a lockout after too many wrong PINs, or 0.
  int lockMinutesLeft(String empId) {
    final until = lockedUntil[empId];
    if (until == null) return 0;
    final left = DateTime.parse(until).difference(now).inSeconds;
    return left <= 0 ? 0 : (left / 60).ceil();
  }

  /// Signs in with a PIN. Returns null on success or the reason it failed.
  Future<String?> signIn(String empId, String pin) async {
    if (online) {
      final r = await backend!.signIn(empId, pin);
      if (r.needsPin) {
        _hasPin.remove(empId);
        notifyListeners();
        return 'PIN belum ditetapkan.';
      }
      if (r.error != null) return r.error;
      return _startSession(empId);
    }
    final e = employeeById(empId);
    if (e == null || !e.active) return 'Akaun tidak aktif.';
    final locked = lockMinutesLeft(empId);
    if (locked > 0) return 'Terlalu banyak cubaan salah. Cuba lagi dalam $locked minit.';
    if (e.pinHash == null) return 'PIN belum ditetapkan.';
    if (hashPin(pin, e.pinSalt ?? '') != e.pinHash) {
      final n = (failedPins[empId] ?? 0) + 1;
      failedPins[empId] = n;
      if (n >= maxPinAttempts) {
        failedPins.remove(empId);
        lockedUntil[empId] = now.add(const Duration(minutes: lockMinutes)).toIso8601String();
        await _commit();
        return 'PIN salah $maxPinAttempts kali. Akaun dikunci $lockMinutes minit.';
      }
      await _commit();
      return 'PIN salah. ${maxPinAttempts - n} cubaan lagi.';
    }
    failedPins.remove(empId);
    lockedUntil.remove(empId);
    currentUserId = empId;
    signedInAt = now.toIso8601String();
    await _commit();
    return null;
  }

  /// First sign-in on an account without a PIN: choose one.
  Future<String?> createPin(String empId, String pin) async {
    if (online) {
      final err = pinProblem(pin);
      if (err != null) return err;
      final r = await backend!.createPin(empId, pin);
      if (r.error != null) return r.error;
      _hasPin.add(empId);
      return _startSession(empId);
    }
    final e = employeeById(empId);
    if (e == null || e.pinHash != null) return 'PIN sudah ditetapkan.';
    final err = pinProblem(pin);
    if (err != null) return err;
    _setPin(e, pin);
    currentUserId = empId;
    signedInAt = now.toIso8601String();
    await _commit();
    return null;
  }

  Future<String?> changePin(String oldPin, String newPin) async {
    if (online) {
      final err = pinProblem(newPin);
      if (err != null) return err;
      return backend!.changePin(oldPin, newPin);
    }
    final e = me!;
    if (hashPin(oldPin, e.pinSalt ?? '') != e.pinHash) return 'PIN lama salah.';
    final err = pinProblem(newPin);
    if (err != null) return err;
    _setPin(e, newPin);
    await _commit();
    return null;
  }

  /// Manager clears an employee's PIN; they choose a new one at next sign-in.
  Future<void> resetPin(String empId) async {
    if (!isAdmin) return;
    if (online) {
      final err = await backend!.resetPin(empId);
      if (err != null) {
        syncError = err;
      } else {
        _hasPin.remove(empId);
        _log('Set semula PIN', nameOf(empId));
        await _commit();
      }
      notifyListeners();
      return;
    }
    final e = employeeById(empId)!;
    e.pinHash = null;
    e.pinSalt = null;
    lockedUntil.remove(empId);
    failedPins.remove(empId);
    _log('Set semula PIN', e.name);
    await _commit();
  }

  Future<String?> _startSession(String empId) async {
    currentUserId = empId;
    signedInAt = DateTime.now().toIso8601String();
    try {
      await _afterSignIn();
    } catch (e) {
      currentUserId = null;
      return 'Tidak dapat memuat data: $e';
    }
    await _saveDevice();
    notifyListeners();
    return null;
  }

  /// Online: create the company on an empty server with its first manager,
  /// who signs in straight away.
  Future<String?> setUpCompany(String managerName, String companyName, String pin, {String setupCode = ''}) async {
    if (!online) return 'Hanya untuk versi pelayan.';
    final err = pinProblem(pin);
    if (err != null) return err;
    final manager = Employee(
      id: 'm${_id()}',
      name: managerName.trim(),
      position: 'Pengurus',
      dept: 'Pengurusan',
      joinDate: DateTime(now.year, now.month, now.day),
      isAdmin: true,
      leaveAnnual: 8,
      leaveMedical: 14,
    );
    final s = CompanySettings(name: companyName.trim(), setupDone: false);
    final r = await backend!.bootstrap(manager.toJson(), s.toJson(), pin, setupCode);
    if (r.error != null) return r.error;
    _hasPin.add(manager.id);
    return _startSession(manager.id);
  }

  static String? pinProblem(String pin) {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) return 'PIN mesti 6 digit.';
    if (RegExp(r'^(\d)\1{5}$').hasMatch(pin) || '0123456789'.contains(pin) || '9876543210'.contains(pin)) {
      return 'PIN terlalu mudah diteka. Elak nombor berulang atau berturutan.';
    }
    return null;
  }

  void _setPin(Employee e, String pin) {
    final salt = List.generate(16, (_) => math.Random.secure().nextInt(256))
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    e.pinSalt = salt;
    e.pinHash = hashPin(pin, salt);
  }

  @visibleForTesting
  Future<void> signInForTest(String empId) async {
    currentUserId = empId;
    signedInAt = now.toIso8601String();
    notifyListeners();
  }

  /// Records a manager action in the audit log.
  Future<void> logAction(String action, [String detail = '']) async {
    _log(action, detail);
    await _commit();
  }

  void _log(String action, [String detail = '']) {
    audit.insert(0, AuditEntry(at: now, by: me?.name ?? 'Sistem', action: action, detail: detail));
    if (audit.length > 500) audit.removeRange(500, audit.length);
  }

  /// Decisions on my requests I have not looked at yet.
  List<HrRequest> unseenDecisions() {
    final e = me;
    if (e == null) return [];
    final since = seenUpTo[e.id];
    return requests
        .where((r) =>
            r.empId == e.id &&
            r.decidedAt != null &&
            (since == null || r.decidedAt!.isAfter(DateTime.parse(since))))
        .toList();
  }

  Future<void> markDecisionsSeen() async {
    if (me == null || unseenDecisions().isEmpty) return;
    seenUpTo[me!.id] = now.toIso8601String();
    await _commit();
  }

  /// Full years of service on [at] (default today).
  static int serviceYears(Employee e, DateTime at) {
    var y = at.year - e.joinDate.year;
    if (at.month < e.joinDate.month || (at.month == e.joinDate.month && at.day < e.joinDate.day)) y--;
    return y < 0 ? 0 : y;
  }

  /// Employment Act 1955 minimum paid leave for the length of service:
  /// annual 8/12/16 days and sick 14/18/22 days (<2, 2–5, 5+ years).
  static ({int annual, int sick}) statutoryLeave(Employee e, DateTime at) {
    final y = serviceYears(e, at);
    if (y < 2) return (annual: 8, sick: 14);
    if (y < 5) return (annual: 12, sick: 18);
    return (annual: 16, sick: 22);
  }

  /// Active employees whose leave entitlement is below the statutory minimum.
  List<Employee> belowStatutoryLeave() => activeEmployees.where((e) {
        final m = statutoryLeave(e, now);
        return e.leaveAnnual < m.annual || e.leaveMedical < m.sick;
      }).toList();

  /// Days of [type] still available after approved and pending requests,
  /// for [year] (default this year).
  double? availableLeave(String empId, String type, {int? year}) {
    final b = leaveBalance(empId, type, year: year);
    return b == null ? null : b - usedLeave(empId, type, status: ReqStatus.pending, year: year);
  }

  /// An existing leave request (not rejected) of [empId] overlapping the dates.
  HrRequest? overlappingLeave(String empId, String from, String to) => requests
      .where((r) =>
          r.kind == ReqKind.leave &&
          r.empId == empId &&
          r.status != ReqStatus.rejected &&
          r.from!.compareTo(to) <= 0 &&
          r.to!.compareTo(from) >= 0)
      .firstOrNull;

  /// Approved half-day leave on [date]: 'am', 'pm' or null.
  String? halfDayLeave(String empId, String date) => requests
      .where((r) =>
          r.kind == ReqKind.leave &&
          r.empId == empId &&
          r.status == ReqStatus.approved &&
          r.halfDay != null &&
          r.from == date)
      .firstOrNull
      ?.halfDay;

  Future<void> addHoliday(String date, String name) async {
    if (!isAdmin) return;
    if (!settings.holidays.contains(date)) settings.holidays.add(date);
    settings.holidays.sort();
    settings.holidayNames[date] = name;
    _log('Tambah cuti umum', '$date $name');
    await _commit();
  }

  Future<void> removeHoliday(String date) async {
    if (!isAdmin) return;
    settings.holidays.remove(date);
    final name = settings.holidayNames.remove(date) ?? '';
    _log('Buang cuti umum', '$date $name');
    await _commit();
  }

  Future<void> deleteAnnouncement(String id) async {
    if (!isAdmin) return;
    final a = announcements.where((x) => x.id == id).firstOrNull;
    if (a == null) return;
    announcements.remove(a);
    _log('Padam pengumuman', a.title);
    await _commit();
  }

  /// Set or clear a profile picture: your own, or anyone's as a manager.
  Future<void> setProfilePhoto(String empId, String? photo) async {
    if (me == null || (empId != me!.id && !isAdmin)) return;
    final e = employeeById(empId)!;
    e.photo = photo;
    if (empId != me!.id) _log(photo == null ? 'Buang gambar profil' : 'Tukar gambar profil', e.name);
    await _commit();
  }

  Future<void> recordConsent() async {
    me!.consentAt = now.toIso8601String();
    await _commit();
  }

  Future<void> signOut() async {
    if (online) {
      _unlisten?.call();
      _unlisten = null;
      currentUserId = null;
      signedInAt = null;
      syncError = null;
      await backend!.signOut();
      try {
        await _loadDirectory();
      } catch (_) {}
      await _saveDevice();
      notifyListeners();
      return;
    }
    currentUserId = null;
    signedInAt = null;
    await _save();
    notifyListeners();
  }

  // ---------------------------------------------------------------- queries
  Employee? employeeById(String id) {
    for (final e in employees) {
      if (e.id == id) return e;
    }
    return null;
  }

  String nameOf(String id) => employeeById(id)?.name ?? '(bekas pekerja)';

  List<Employee> get activeEmployees =>
      employees.where((e) => e.active).toList()..sort((a, b) => a.name.compareTo(b.name));

  /// Staff who clock in (everyone active except pure admin accounts).
  List<Employee> get staff => activeEmployees.where((e) => !e.isAdmin || e.salary > 0).toList();

  List<HrRequest> requestsOf(String empId, [ReqKind? kind]) => requests
      .where((r) => r.empId == empId && (kind == null || r.kind == kind))
      .toList()
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  List<HrRequest> pending([ReqKind? kind]) => requests
      .where((r) => r.status == ReqStatus.pending && (kind == null || r.kind == kind))
      .toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  bool isWorkday(DateTime d) {
    final wd = d.weekday; // Mon=1 .. Sun=7
    return !settings.weekendDays.contains(wd) && !settings.holidays.contains(ymd(d));
  }

  double workdays(String from, String to) {
    var d = parseYmd(from);
    final end = parseYmd(to);
    var n = 0;
    while (!d.isAfter(end)) {
      if (isWorkday(d)) n++;
      d = d.add(const Duration(days: 1));
    }
    return n.toDouble();
  }

  double leaveDays(String from, String to, String? half) {
    final n = workdays(from, to);
    return half != null && from == to ? math.min(n, 0.5) : n;
  }

  int entitlement(Employee e, String type) => switch (type) {
        'Cuti Tahunan' => e.leaveAnnual,
        'Cuti Sakit' => e.leaveMedical,
        _ => -1,
      };

  double usedLeave(String empId, String type, {ReqStatus status = ReqStatus.approved, int? year}) {
    final yr = '${year ?? now.year}';
    return requests
        .where((r) =>
            r.kind == ReqKind.leave &&
            r.empId == empId &&
            r.leaveType == type &&
            r.status == status &&
            (r.from ?? '').startsWith(yr))
        .fold(0.0, (s, r) => s + r.days);
  }

  /// Remaining days, or null for leave types without a fixed entitlement.
  double? leaveBalance(String empId, String type, {int? year}) {
    final e = employeeById(empId);
    if (e == null) return null;
    final ent = entitlement(e, type);
    if (ent < 0) return null;
    return ent - usedLeave(empId, type, year: year);
  }

  AttendanceRecord? attendanceOn(String empId, String date) => attendance['${empId}_$date'];

  List<AttendanceRecord> attendanceOf(String empId, String monthKey) =>
      attendance.values.where((a) => a.empId == empId && a.date.startsWith(monthKey)).toList()
        ..sort((a, b) => b.date.compareTo(a.date));

  /// The shift someone works on a date: their roster entry, else the normal
  /// day on company working days. Null means a day off.
  Shift? shiftFor(String empId, String date) {
    final r = roster['${empId}_$date'];
    if (r == 'off') return null;
    if (r != null) {
      for (final sh in settings.allShifts) {
        if (sh.id == r) return sh;
      }
    }
    return isWorkday(parseYmd(date)) ? settings.defaultShift : null;
  }

  /// Shift used to judge a record: the rostered one, or the normal day for
  /// someone who came in on a day off.
  Shift _shiftOf(AttendanceRecord a) => shiftFor(a.empId, a.date) ?? settings.defaultShift;

  /// Late against the shift start, unless the morning was approved leave.
  bool isLate(AttendanceRecord a) =>
      a.clockIn != null && a.clockIn!.compareTo(_shiftOf(a).start) > 0 && halfDayLeave(a.empId, a.date) != 'am';

  Future<void> setRoster(String empId, String date, String? shiftId) async {
    if (!isAdmin) return;
    final key = '${empId}_$date';
    if (shiftId == null) {
      roster.remove(key);
    } else {
      roster[key] = shiftId;
    }
    await _commit();
  }

  /// Copy every roster entry from the week starting [fromMonday] to the week
  /// starting [toMonday]. Returns how many entries were copied.
  Future<int> copyRosterWeek(DateTime fromMonday, DateTime toMonday) async {
    if (!isAdmin) return 0;
    var n = 0;
    for (var i = 0; i < 7; i++) {
      final from = ymd(fromMonday.add(Duration(days: i))), to = ymd(toMonday.add(Duration(days: i)));
      for (final e in staff) {
        final v = roster['${e.id}_$from'];
        final key = '${e.id}_$to';
        if (v == null) {
          roster.remove(key);
        } else {
          roster[key] = v;
          n++;
        }
      }
    }
    _log('Salin roster', '${ymd(fromMonday)} → ${ymd(toMonday)} · $n entri');
    await _commit();
    return n;
  }

  Future<void> saveShift(Shift sh) async {
    if (!isAdmin) return;
    final i = settings.shifts.indexWhere((x) => x.id == sh.id);
    if (i >= 0) {
      settings.shifts[i] = sh;
    } else {
      settings.shifts.add(sh);
    }
    _log('Simpan syif', sh.label);
    await _commit();
  }

  Future<void> deleteShift(String id) async {
    if (!isAdmin) return;
    settings.shifts.removeWhere((x) => x.id == id);
    roster.removeWhere((_, v) => v == id);
    _log('Padam syif', id);
    await _commit();
  }

  // ---------------------------------------------------------------- jobs
  JobType? jobType(String id) {
    for (final t in settings.jobTypes) {
      if (t.id == id) return t;
    }
    return null;
  }

  List<Job> jobsIn(String month, {String? empId}) => jobs
      .where((j) => j.date.startsWith(month) && (empId == null || j.staff.containsKey(empId)))
      .toList()
    ..sort((a, b) => b.date.compareTo(a.date));

  double jobCommission(String empId, String month) =>
      round2(jobsIn(month, empId: empId).fold(0.0, (s, j) => s + (j.staff[empId] ?? 0)));

  Future<String?> saveJob(Job j) async {
    if (!isAdmin) return 'Hanya pengurus boleh merekod job.';
    if (j.title.trim().isEmpty) return 'Isi nama job.';
    if (j.staff.isEmpty) return 'Pilih sekurang-kurangnya seorang staf.';
    if (j.staff.values.any((v) => v < 0 || v > 100000)) return 'Komisen tidak sah.';
    final old = jobs.where((x) => x.id == j.id).firstOrNull;
    for (final m in {j.date.substring(0, 7), if (old != null) old.date.substring(0, 7)}) {
      if (payrun(m) != null) return 'Gaji ${monthLabel(m)} sudah dimuktamadkan. Buka semula dahulu.';
    }
    if (old != null) jobs.remove(old);
    jobs.add(j);
    _log(old == null ? 'Rekod job' : 'Kemas kini job',
        '${j.title} · ${j.date} · ${j.staff.entries.map((e) => '${nameOf(e.key)} ${e.value.toStringAsFixed(2)}').join(', ')}');
    await _commit();
    return null;
  }

  Future<String?> deleteJob(String id) async {
    if (!isAdmin) return 'Hanya pengurus boleh memadam job.';
    final j = jobs.where((x) => x.id == id).firstOrNull;
    if (j == null) return null;
    if (payrun(j.date.substring(0, 7)) != null) return 'Gaji bulan ini sudah dimuktamadkan.';
    jobs.remove(j);
    _log('Padam job', '${j.title} · ${j.date}');
    await _commit();
    return null;
  }

  String newId() => _id();

  Future<int> importEmployees(List<Employee> list) async {
    if (!isAdmin || list.isEmpty) return 0;
    employees.addAll(list);
    _log('Import pekerja', '${list.length} orang: ${list.map((e) => e.name).join(', ')}');
    await _commit();
    return list.length;
  }

  Future<void> finishSetup() async {
    if (!isAdmin) return;
    settings.setupDone = true;
    _log('Tetapan permulaan selesai');
    await _commit();
  }

  /// Wipe the demo and start a real company with one manager, who creates a
  /// PIN at first sign-in and is then guided through setup.
  Future<void> startFresh(String managerName, String companyName) async {
    if (!isDemo && !isAdmin) return; // real data: only a signed-in manager
    isDemo = false;
    branchFilter = null;
    payslipsSeen = {};
    toursSeen = {};
    employees = [
      Employee(
        id: 'm${_id()}',
        name: managerName.trim(),
        position: 'Pengurus',
        dept: 'Pengurusan',
        joinDate: DateTime(now.year, now.month, now.day),
        isAdmin: true,
        leaveAnnual: 8,
        leaveMedical: 14,
      ),
    ];
    requests = [];
    attendance = {};
    announcements = [];
    payruns = [];
    audit = [];
    adjustments = {};
    roster = {};
    jobs = [];
    seenUpTo = {};
    failedPins = {};
    lockedUntil = {};
    settings = CompanySettings(name: companyName.trim(), setupDone: false);
    currentUserId = null;
    await _commit();
  }

  /// Fixed-date federal holidays for [year]. Islamic, Chinese, Hindu and
  /// Kelantan state holidays move each year and must be added by hand.
  static List<(String, String)> fixedHolidays(int year) {
    var agong = DateTime(year, 6, 1); // first Monday of June
    while (agong.weekday != DateTime.monday) {
      agong = agong.add(const Duration(days: 1));
    }
    return [
      ('$year-05-01', 'Hari Pekerja'),
      (ymd(agong), 'Hari Keputeraan Yang di-Pertuan Agong'),
      ('$year-08-31', 'Hari Kebangsaan'),
      ('$year-09-16', 'Hari Malaysia'),
      ('$year-12-25', 'Hari Krismas'),
    ];
  }

  Future<void> saveJobTypes(List<JobType> types) async {
    if (!isAdmin) return;
    settings.jobTypes = types;
    _log('Kemas kini jenis job', types.map((x) => '${x.name} ${x.rate.toStringAsFixed(2)}').join(', '));
    await _commit();
  }

  List<HrRequest> onLeave(String date) => requests
      .where((r) =>
          r.kind == ReqKind.leave &&
          r.status == ReqStatus.approved &&
          r.from!.compareTo(date) <= 0 &&
          r.to!.compareTo(date) >= 0)
      .toList();

  PayRun? payrun(String month) {
    for (final p in payruns) {
      if (p.month == month) return p;
    }
    return null;
  }

  List<(String, PayLine)> payslipsOf(String empId) {
    final out = <(String, PayLine)>[];
    for (final p in payruns) {
      for (final l in p.lines) {
        if (l.empId == empId) out.add((p.month, l));
      }
    }
    out.sort((a, b) => b.$1.compareTo(a.$1));
    return out;
  }

  double overtimePay(HrRequest r) {
    final e = employeeById(r.empId);
    if (e == null) return 0;
    return round2(hourlyOrp(e.salary) * r.rate * r.hours);
  }

  /// Pay, KWSP, PCB and zakat from finalised months earlier in the same
  /// year, plus any opening balance entered for this employee.
  MtdHistory _mtdHistory(Employee e, String month) {
    final year = month.substring(0, 4);
    var gross = 0, epf = 0, pcb = 0, zakat = 0;
    for (final run in payruns) {
      if (!run.month.startsWith(year) || run.month.compareTo(month) >= 0) continue;
      for (final l in run.lines.where((l) => l.empId == e.id)) {
        gross += toSen(l.gross);
        epf += toSen(l.epfEe);
        pcb += toSen(l.pcb);
        zakat += toSen(l.zakat);
      }
    }
    if ('${e.openingYear}' == year) {
      gross += toSen(e.openingGross);
      epf += toSen(e.openingEpf);
      pcb += toSen(e.openingPcb);
      zakat += toSen(e.openingZakat);
    }
    return MtdHistory(gross: gross, epf: epf, mtd: pcb, zakat: zakat);
  }

  /// Year-to-date totals up to and including [month], for the payslip.
  ({double gross, double epf, double socso, double eis, double pcb, double zakat}) yearToDate(String empId, String month,
      {PayLine? current}) {
    final year = month.substring(0, 4);
    var g = 0.0, ep = 0.0, so = 0.0, ei = 0.0, p = 0.0, z = 0.0;
    void add(PayLine l) {
      g += l.gross;
      ep += l.epfEe;
      so += l.socsoEe + l.skbbkEe;
      ei += l.eisEe;
      p += l.pcb;
      z += l.zakat;
    }

    for (final run in payruns) {
      if (!run.month.startsWith(year) || run.month.compareTo(month) > 0) continue;
      if (run.month == month && current != null) continue;
      for (final l in run.lines.where((l) => l.empId == empId)) {
        add(l);
      }
    }
    if (current != null) add(current);
    final e = employeeById(empId);
    if (e != null && '${e.openingYear}' == year) {
      g += e.openingGross;
      ep += e.openingEpf;
      p += e.openingPcb;
      z += e.openingZakat;
    }
    return (gross: round2(g), epf: round2(ep), socso: round2(so), eis: round2(ei), pcb: round2(p), zakat: round2(z));
  }

  /// Employees whose PCB for [month] lacks earlier pay this year: months
  /// they worked here that are neither finalised in the system nor covered
  /// by an opening balance.
  List<Employee> missingPayHistory(String month) {
    final year = int.parse(month.substring(0, 4)), m = int.parse(month.substring(5));
    return activeEmployees.where((e) {
      if (e.salary <= 0 || e.openingYear == year) return false;
      final from = e.joinDate.year < year ? 1 : (e.joinDate.year == year ? e.joinDate.month : 13);
      for (var k = from; k < m; k++) {
        final key = '$year-${two(k)}';
        final run = payrun(key);
        if (run == null || !run.lines.any((l) => l.empId == e.id)) return true;
      }
      return false;
    }).toList();
  }

  /// Leave days of [type] approved in [month]'s year with a start date up
  /// to the end of [month].
  double _leaveUsedTo(String empId, String type, String month) {
    final year = month.substring(0, 4);
    final end = ymd(DateTime(int.parse(year), int.parse(month.substring(5)) + 1, 0));
    return requests
        .where((r) =>
            r.kind == ReqKind.leave &&
            r.empId == empId &&
            r.leaveType == type &&
            r.status == ReqStatus.approved &&
            (r.from ?? '').startsWith(year) &&
            r.from!.compareTo(end) <= 0)
        .fold(0.0, (s, r) => s + r.days);
  }

  /// Approved overtime in [month] grouped by rate: (rate, hours, amount).
  List<(double, double, double)> _otItems(Employee e, String month) {
    final by = <double, (double, double)>{};
    for (final r in requests.where((r) =>
        r.kind == ReqKind.overtime &&
        r.empId == e.id &&
        r.status == ReqStatus.approved &&
        payMonthOf(r) == month)) {
      final cur = by[r.rate] ?? (0.0, 0.0);
      by[r.rate] = (cur.$1 + r.hours, cur.$2 + overtimePay(r));
    }
    final keys = by.keys.toList()..sort();
    return [for (final k in keys) (k, by[k]!.$1, round2(by[k]!.$2))];
  }

  /// Borang EA figures from finalised months of [year] plus any opening
  /// balance recorded for that year. Null when there is nothing to report.
  EaData? eaData(String empId, int year) {
    final e = employeeById(empId);
    if (e == null) return null;
    var salary = 0.0, cb = 0.0, allow = 0.0, pcb = 0.0, zakat = 0.0, epf = 0.0, socso = 0.0, skbbk = 0.0, eis = 0.0;
    var months = 0;
    for (final run in payruns.where((r) => r.month.startsWith('$year-'))) {
      for (final l in run.lines.where((l) => l.empId == empId)) {
        months++;
        salary += l.basic - l.unpaidLeave + l.overtime;
        cb += l.commission + l.jobCommission + l.bonus;
        allow += l.allowance + l.extraAllowance;
        pcb += l.pcb;
        zakat += l.zakat;
        epf += l.epfEe;
        socso += l.socsoEe;
        skbbk += l.skbbkEe;
        eis += l.eisEe;
      }
    }
    final opening = e.openingYear == year ? e.openingGross : 0.0;
    if (months == 0 && opening == 0) return null;
    return EaData(
      year: year,
      employee: e,
      salary: round2(salary + opening),
      commissionBonus: round2(cb),
      allowances: round2(allow),
      pcb: round2(pcb + (e.openingYear == year ? e.openingPcb : 0)),
      zakat: round2(zakat + (e.openingYear == year ? e.openingZakat : 0)),
      epf: round2(epf + (e.openingYear == year ? e.openingEpf : 0)),
      socso: round2(socso),
      skbbk: round2(skbbk),
      eis: round2(eis),
      openingIncluded: opening,
    );
  }

  /// Average gross pay over the last [n] finalised payslips, and how many
  /// payslips that average covers.
  ({double average, int months}) averageGross(String empId, {int n = 3}) {
    final slips = payslipsOf(empId).take(n).toList();
    if (slips.isEmpty) return (average: 0, months: 0);
    return (average: round2(slips.fold(0.0, (s, x) => s + x.$2.gross) / slips.length), months: slips.length);
  }

  /// Payslips each employee has opened, as 'empId_yyyy-mm'.
  Set<String> payslipsSeen = {};

  /// The newest finalised payslip [empId] has not opened yet.
  String? unseenPayslip(String empId) {
    final slips = payslipsOf(empId);
    if (slips.isEmpty) return null;
    final month = slips.first.$1;
    return payslipsSeen.contains('${empId}_$month') ? null : month;
  }

  Future<void> markPayslipSeen(String empId, String month) async {
    if (payslipsSeen.add('${empId}_$month')) await _commit();
  }

  /// Salary payment date for [month]: the set day of the following month
  /// (the Employment Act allows up to the 7th), or the month's last day.
  DateTime payDateFor(String month) {
    final p = month.split('-');
    final y = int.parse(p[0]), m = int.parse(p[1]);
    final d = settings.payDay;
    return d <= 0 ? DateTime(y, m + 1, 0) : DateTime(y, m + 1, d);
  }

  /// The month a request's pay effect goes into (see [HrRequest.payMonth]).
  String payMonthOf(HrRequest r) => r.payMonth ?? (r.date ?? r.from ?? '').padRight(7).substring(0, 7);

  /// Whether [e] is paid for [month]: employed for at least one day of it.
  bool paidIn(Employee e, String month) {
    final p = month.split('-');
    final first = DateTime(int.parse(p[0]), int.parse(p[1]), 1);
    final last = DateTime(first.year, first.month + 1, 0);
    if (e.salary <= 0 || e.joinDate.isAfter(last)) return false;
    if (e.lastDay != null) return !parseYmd(e.lastDay!).isBefore(first);
    return e.active;
  }

  /// Calendar days employed in [month] and the days in the month.
  ({int paid, int days}) _daysEmployed(Employee e, String month) {
    final p = month.split('-');
    final first = DateTime(int.parse(p[0]), int.parse(p[1]), 1);
    final last = DateTime(first.year, first.month + 1, 0);
    final start = e.joinDate.isAfter(first) ? DateTime(e.joinDate.year, e.joinDate.month, e.joinDate.day) : first;
    final endDay = e.lastDay == null ? last : parseYmd(e.lastDay!);
    final end = endDay.isBefore(last) ? endDay : last;
    final paid = end.isBefore(start) ? 0 : end.difference(start).inDays + 1;
    return (paid: paid, days: last.day);
  }

  PayLine computeLine(Employee e, String month) {
    final ot = round2(requests
        .where((r) =>
            r.kind == ReqKind.overtime &&
            r.empId == e.id &&
            r.status == ReqStatus.approved &&
            payMonthOf(r) == month)
        .fold(0.0, (s, r) => s + overtimePay(r)));
    final claims = round2(requests
        .where((r) =>
            r.kind == ReqKind.claim &&
            r.empId == e.id &&
            r.status == ReqStatus.approved &&
            payMonthOf(r) == month)
        .fold(0.0, (s, r) => s + r.amount));
    final unpaidDays = requests
        .where((r) =>
            r.kind == ReqKind.leave &&
            r.empId == e.id &&
            r.leaveType == 'Cuti Tanpa Gaji' &&
            r.status == ReqStatus.approved)
        .fold(0.0, (s, r) {
      // Approved after its month closed: the whole deduction goes into the
      // pay month. Otherwise each month takes its own days.
      final pm = r.payMonth;
      if (pm != null && !r.from!.startsWith(pm)) return s + (pm == month ? r.days : 0);
      return s + _daysInMonth(r, month);
    });
    // Joined or left during the month: basic and fixed allowance by calendar
    // days employed (Employment Act 1955, incomplete month).
    final span = _daysEmployed(e, month);
    final partial = span.paid < span.days;
    final basic = partial ? round2(e.salary * span.paid / span.days) : e.salary;
    final allowance = partial ? round2(e.allowance * span.paid / span.days) : e.allowance;
    final unpaid = round2(e.salary / 26 * unpaidDays);
    final adj = adjustments['${month}_${e.id}'] ?? PayAdjustment();
    final jobPay = jobCommission(e.id, month);
    final otHours = requests
        .where((r) =>
            r.kind == ReqKind.overtime &&
            r.empId == e.id &&
            r.status == ReqStatus.approved &&
            payMonthOf(r) == month)
        .fold(0.0, (s, r) => s + r.hours);

    // Normal remuneration is paid every month (salary, fixed allowance,
    // overtime, commission); additional remuneration is one-off (bonus,
    // extra allowance). LHDN taxes them with different formulas.
    final normal = toSen(basic + allowance + ot + adj.commission + jobPay - unpaid);
    final additional = toSen(adj.bonus + adj.extraAllowance);
    final gross = normal + additional;
    // Overtime is not a KWSP wage; an annual bonus is not a PERKESO/SIP wage.
    final epfWage = gross - toSen(ot);
    final socsoWage = gross - toSen(adj.bonus);
    final old = sixtyOrOlderFor(e.birthDate, month);

    final epf = epfSen(epfWage, age60: old, bonus: toSen(adj.bonus));
    final epfOnNormal = epfSen(epfWage - additional, age60: old).ee;
    final socso = socsoSen(socsoWage, age60: old);
    final eis = eisSen(socsoWage, age60: old);
    final skbbk = e.skbbk ? skbbkSen(socsoWage, month) : 0;
    final zakat = toSen(e.zakat);
    final tax = mtd(
      month: int.parse(month.substring(5)),
      normal: normal,
      epfNormal: epfOnNormal,
      additional: additional,
      epfAdditional: math.max(0, epf.ee - epfOnNormal),
      category: e.taxCategory,
      children: e.children,
      zakat: zakat,
      history: _mtdHistory(e, month),
    );
    final ded = epf.ee + socso.ee + skbbk + eis.ee + tax.net + zakat + toSen(adj.otherDeduction);
    return PayLine(
      empId: e.id,
      name: e.name,
      position: e.position,
      ic: e.ic,
      bank: e.bank,
      bankAcc: e.bankAcc,
      basic: basic,
      allowance: allowance,
      daysPaid: partial ? span.paid : 0,
      monthDays: partial ? span.days : 0,
      overtime: ot,
      unpaidLeave: unpaid,
      gross: toRm(gross),
      epfEe: toRm(epf.ee),
      epfEr: toRm(epf.er),
      socsoEe: toRm(socso.ee),
      socsoEr: toRm(socso.er),
      eisEe: toRm(eis.ee),
      eisEr: toRm(eis.er),
      pcb: toRm(tax.net),
      claims: claims,
      net: toRm(gross - ded + toSen(claims)),
      bonus: adj.bonus,
      commission: adj.commission,
      extraAllowance: adj.extraAllowance,
      otherDeduction: adj.otherDeduction,
      adjustNote: adj.note,
      jobCommission: jobPay,
      skbbkEe: toRm(skbbk),
      zakat: toRm(zakat),
      staffNo: e.staffNo,
      dept: e.dept,
      epfNo: e.epfNo,
      socsoNo: e.socsoNo.isNotEmpty ? e.socsoNo : e.ic,
      taxNo: e.taxNo,
      joinDate: ymd(e.joinDate),
      unpaidDays: unpaidDays,
      otHours: otHours,
      annualEnt: e.leaveAnnual.toDouble(),
      annualUsed: _leaveUsedTo(e.id, 'Cuti Tahunan', month),
      sickEnt: e.leaveMedical.toDouble(),
      sickUsed: _leaveUsedTo(e.id, 'Cuti Sakit', month),
      otItems: _otItems(e, month),
      branch: settings.multiBranch ? branchOf(e).name : '',
      jobCount: jobsIn(month, empId: e.id).length,
    );
  }

  double _daysInMonth(HrRequest r, String month) {
    if (r.from == r.to) return r.from!.startsWith(month) ? r.days : 0;
    final start = '$month-01';
    final p = month.split('-');
    final end = ymd(DateTime(int.parse(p[0]), int.parse(p[1]) + 1, 0));
    final a = r.from!.compareTo(start) > 0 ? r.from! : start;
    final b = r.to!.compareTo(end) < 0 ? r.to! : end;
    return b.compareTo(a) < 0 ? 0 : workdays(a, b);
  }

  /// Everyone paid for [month]: includes staff who left during it and
  /// excludes anyone who has not started yet.
  List<PayLine> draftLines(String month) =>
      (employees.where((e) => paidIn(e, month)).toList()..sort((a, b) => a.name.compareTo(b.name)))
          .map((e) => computeLine(e, month))
          .toList();

  // ---------------------------------------------------------------- actions
  String _id() => '${now.microsecondsSinceEpoch}${math.Random().nextInt(999)}';

  /// The closest branch with a punch location, and the distance to it in
  /// metres; null when either point is unknown.
  ({Branch branch, double distance})? nearestBranch(double? lat, double? lng) {
    if (lat == null || lng == null) return null;
    ({Branch branch, double distance})? best;
    for (final b in settings.branches.where((b) => b.hasLocation)) {
      final d = haversineM(lat, lng, b.lat!, b.lng!);
      if (best == null || d < best.distance) best = (branch: b, distance: d);
    }
    return best;
  }

  /// Metres from the nearest branch, or null when either point is unknown.
  double? distanceToOffice(double? lat, double? lng) => nearestBranch(lat, lng)?.distance;

  /// Whether a punch here needs a reason (and is flagged for HR): outside
  /// the radius of every branch.
  bool outsideAt(double? lat, double? lng) {
    if (!settings.requireLocation || !settings.hasOffice) return false;
    final n = nearestBranch(lat, lng);
    return n == null || n.distance > n.branch.radiusM;
  }

  /// [outsideAt] for a distance already measured to the main branch.
  bool outsideArea(double? distance) =>
      settings.requireLocation && settings.hasOffice && (distance == null || distance > settings.radiusM);

  // --------------------------------------------------------------- branches
  Branch branchOf(Employee e) => settings.branchById(e.branchId);

  /// Branch shown on manager screens on this device; null = all branches.
  String? branchFilter;

  void setBranchFilter(String? id) {
    branchFilter = id;
    notifyListeners();
  }

  /// Whether [e] is in [branchId] (null = every branch).
  bool inBranch(Employee e, String? branchId) => branchId == null || branchOf(e).id == branchId;

  /// Salaried staff in the branch chosen in the filter bar.
  List<Employee> get staffInFilter => staff.where((e) => inBranch(e, branchFilter)).toList();

  /// Whether an employee id belongs to the branch chosen in the filter bar.
  bool inFilter(String empId) {
    final e = employeeById(empId);
    return e == null || inBranch(e, branchFilter);
  }

  /// The branch a job belongs to ('' = main branch).
  String jobBranch(Job j) => settings.branchById(j.branchId).id;

  /// Active employees of a branch (null = all).
  List<Employee> staffOf(String? branchId) => activeEmployees.where((e) => inBranch(e, branchId)).toList();

  Future<String?> saveBranch(Branch b) async {
    if (!isAdmin) return 'Hanya pengurus boleh ubah cawangan.';
    if (b.name.trim().isEmpty) return 'Nama cawangan diperlukan.';
    final i = settings.branches.indexWhere((x) => x.id == b.id);
    if (i >= 0) {
      settings.branches[i] = b;
    } else {
      settings.branches.add(b);
    }
    _log(i >= 0 ? 'Kemas kini cawangan' : 'Tambah cawangan', b.name);
    await _commit();
    return null;
  }

  /// Removes a branch; its staff and jobs move to the main branch.
  Future<String?> deleteBranch(String id) async {
    if (!isAdmin) return 'Hanya pengurus boleh ubah cawangan.';
    if (settings.branches.first.id == id) return 'Cawangan utama tidak boleh dipadam.';
    final b = settings.branches.where((x) => x.id == id).firstOrNull;
    if (b == null) return null;
    for (final e in employees.where((e) => e.branchId == id)) {
      e.branchId = settings.branches.first.id;
    }
    for (final j in jobs.where((j) => j.branchId == id)) {
      j.branchId = settings.branches.first.id;
    }
    settings.branches.removeWhere((x) => x.id == id);
    if (branchFilter == id) branchFilter = null;
    _log('Padam cawangan', '${b.name} (staf dipindah ke ${settings.branches.first.name})');
    await _commit();
    return null;
  }

  /// Branches short of staff on [date] because of leave (approved or
  /// pending), on days the shop is open.
  List<({Branch branch, int working, int total})> understaffed(String date) {
    if (!isWorkday(parseYmd(date))) return [];
    final out = <({Branch branch, int working, int total})>[];
    for (final b in settings.branches) {
      final team = staffOf(b.id);
      if (team.isEmpty) continue;
      final away = requests
          .where((r) =>
              r.kind == ReqKind.leave &&
              r.status != ReqStatus.rejected &&
              r.from!.compareTo(date) <= 0 &&
              r.to!.compareTo(date) >= 0 &&
              team.any((e) => e.id == r.empId))
          .map((r) => r.empId)
          .toSet()
          .length;
      final working = team.length - away;
      if (working < b.minStaff) out.add((branch: b, working: working, total: team.length));
    }
    return out;
  }

  /// Announcements [e] should see: company-wide plus their branch's.
  List<Announcement> announcementsFor(Employee e) =>
      announcements.where((a) => a.branchId == null || a.branchId == branchOf(e).id).toList();

  bool isFlagged(PunchMark? m) => m != null && m.note.isNotEmpty;

  PunchMark _mark(
          {double? lat, double? lng, double? accuracy, String? photo, String note = '', String? address, String? device}) =>
      PunchMark(
        time: hm(now),
        lat: lat,
        lng: lng,
        accuracy: accuracy,
        distance: distanceToOffice(lat, lng),
        branchId: nearestBranch(lat, lng)?.branch.id,
        photo: photo,
        note: note,
        address: address,
        device: device,
      );

  /// Why a punch cannot be recorded, or null when it can. Location is always
  /// required: a punch is refused while the phone's location is off.
  String? punchBlocker({double? lat, double? lng, String? photo, String note = '', bool mocked = false}) {
    if (lat == null || lng == null) {
      return 'Lokasi telefon perlu dihidupkan untuk punch.';
    }
    if (mocked) {
      return 'Lokasi palsu (mock location) dikesan. Matikan app lokasi palsu dan cuba lagi.';
    }
    if (settings.requireSelfie && (photo == null || photo.isEmpty)) {
      return 'Selfie wajib sebagai bukti punch.';
    }
    if (outsideAt(lat, lng) && note.trim().isEmpty) {
      return 'Nyatakan sebab punch di luar kawasan kedai.';
    }
    return null;
  }

  /// Returns null on success, or the reason the punch was refused.
  Future<String?> punchIn(
      {double? lat,
      double? lng,
      double? accuracy,
      String? photo,
      String note = '',
      bool mocked = false,
      String? address,
      String? device}) async {
    final e = me!;
    final d = ymd(now);
    if (attendanceOn(e.id, d)?.clockIn != null) return 'Anda sudah punch masuk hari ini.';
    if (openRecord(e.id) != null) return 'Punch keluar syif semalam dahulu.';
    final blocked = punchBlocker(lat: lat, lng: lng, photo: photo, note: note, mocked: mocked);
    if (blocked != null) return blocked;
    attendance['${e.id}_$d'] = AttendanceRecord(
      empId: e.id,
      date: d,
      clockIn: hm(now),
      inMark: _mark(lat: lat, lng: lng, accuracy: accuracy, photo: photo, note: note, address: address, device: device),
    );
    await _commit();
    return null;
  }

  /// Returns null on success, or the reason the punch was refused.
  Future<String?> punchOut(
      {double? lat,
      double? lng,
      double? accuracy,
      String? photo,
      String note = '',
      bool mocked = false,
      String? address,
      String? device}) async {
    final rec = openRecord(me!.id);
    if (rec == null) {
      return attendanceOn(me!.id, ymd(now))?.clockOut != null ? 'Anda sudah punch keluar hari ini.' : 'Punch masuk dahulu.';
    }
    final blocked = punchBlocker(lat: lat, lng: lng, photo: photo, note: note, mocked: mocked);
    if (blocked != null) return blocked;
    rec.openBreak?.end = hm(now); // punching out ends any break still running
    rec.clockOut = hm(now);
    rec.outMark = _mark(lat: lat, lng: lng, accuracy: accuracy, photo: photo, note: note, address: address, device: device);
    await _commit();
    return null;
  }

  /// The record someone is clocked in on: today's, or yesterday's still open
  /// after midnight (overnight shifts), within 16 hours of clocking in.
  AttendanceRecord? openRecord(String empId) {
    final today = attendanceOn(empId, ymd(now));
    if (today?.clockIn != null && today!.clockOut == null) return today;
    final y = attendanceOn(empId, ymd(now.subtract(const Duration(days: 1))));
    if (y?.clockIn != null && y!.clockOut == null) {
      final p = y.date.split('-');
      final start = DateTime(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]), int.parse(y.clockIn!.substring(0, 2)),
          int.parse(y.clockIn!.substring(3, 5)));
      if (now.difference(start).inHours < 16) return y;
    }
    return null;
  }

  /// Start a break (meal, prayers) while clocked in.
  Future<String?> startBreak(String label) async {
    final rec = openRecord(me!.id);
    if (rec == null) return 'Punch masuk dahulu.';
    if (rec.openBreak != null) return 'Anda sedang berehat.';
    rec.breaks.add(BreakSession(label: label, start: hm(now)));
    await _commit();
    return null;
  }

  Future<String?> endBreak() async {
    final rec = openRecord(me!.id);
    final b = rec?.openBreak;
    if (b == null) return 'Tiada rehat yang sedang berjalan.';
    b.end = hm(now);
    await _commit();
    return null;
  }

  static int _min(String t) => int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3, 5));

  /// Minutes of one break; a running break counts up to now (today) or to
  /// clock-out.
  int breakMinutes(BreakSession b, {String? until}) {
    final end = b.end ?? until ?? hm(now);
    return _span(b.start, end);
  }

  /// Minutes from [a] to [b] (HH:mm), across midnight when [b] is earlier.
  static int _span(String a, String b) {
    final d = _min(b) - _min(a);
    return d >= 0 ? d : d + 24 * 60;
  }

  /// Minutes worked: clock-in to clock-out (or now while still clocked in
  /// today), less breaks.
  int workedMinutes(AttendanceRecord r) {
    if (r.clockIn == null) return 0;
    final open = r.clockOut == null && identical(openRecord(r.empId), r);
    final end = r.clockOut ?? (open ? hm(now) : r.clockIn!);
    final gross = _span(r.clockIn!, end);
    final breaks = r.breaks.fold<int>(0, (s, b) => s + breakMinutes(b, until: end));
    return math.max(0, gross - breaks);
  }

  /// Minutes after the start time, or 0.
  int lateMinutes(AttendanceRecord r) =>
      r.clockIn == null || !isLate(r) ? 0 : math.max(0, _min(r.clockIn!) - _min(_shiftOf(r).start));

  /// One employee's month: days present, late (with total minutes and dates),
  /// absent, on leave, early leaves and hours worked. Counts up to today.
  MonthSummary monthSummary(Employee e, String month) {
    final p = month.split('-');
    final first = DateTime(int.parse(p[0]), int.parse(p[1]), 1);
    final last = DateTime(first.year, first.month + 1, 0);
    final today = DateTime(now.year, now.month, now.day);
    final sum = MonthSummary();
    for (var d = first; !d.isAfter(last) && !d.isAfter(today); d = d.add(const Duration(days: 1))) {
      final key = ymd(d);
      if (e.joinDate.isAfter(d)) continue;
      final status = dayStatus(e, key);
      final rec = attendanceOn(e.id, key);
      if (status == DayStatus.restDay && rec?.clockIn == null) continue;
      sum.workdays++;
      switch (status) {
        case DayStatus.present:
        case DayStatus.late:
          sum.present++;
          sum.workedMinutes += workedMinutes(rec!);
          if (status == DayStatus.late) {
            sum.lateDays.add(key);
            sum.lateMinutes += lateMinutes(rec);
          }
          if (isEarlyLeave(rec)) sum.earlyLeave++;
          if (isFlagged(rec.inMark) || isFlagged(rec.outMark)) sum.outside++;
        case DayStatus.onLeave:
          sum.leave++;
        case DayStatus.absent:
          // Today does not count as absent until the day is over.
          if (key != ymd(now)) sum.absentDays.add(key);
        case DayStatus.restDay:
        case DayStatus.upcoming:
          break;
      }
    }
    return sum;
  }

  bool isEarlyLeave(AttendanceRecord r) {
    final sh = shiftFor(r.empId, r.date);
    if (r.clockOut == null || sh == null || sh.overnight) return false;
    if (halfDayLeave(r.empId, r.date) == 'pm') return false;
    return r.clockOut!.compareTo(sh.end) < 0;
  }

  /// HR correction of a day's times. Clearing both removes the record.
  /// Returns null on success, or why the times were refused.
  Future<String?> correctAttendance(String empId, String date, String? clockIn, String? clockOut) async {
    if (!isAdmin) return 'Hanya pengurus boleh membetulkan kehadiran.';
    if (clockIn == null && clockOut != null) return 'Masukkan masa masuk.';
    final overnight = shiftFor(empId, date)?.overnight ?? false;
    if (clockIn != null && clockOut != null && clockOut.compareTo(clockIn) <= 0 && !overnight) {
      return 'Masa keluar mesti selepas masa masuk.';
    }
    final key = '${empId}_$date';
    if (clockIn == null && clockOut == null) {
      attendance.remove(key);
    } else {
      final rec = attendance[key] ?? AttendanceRecord(empId: empId, date: date);
      rec.clockIn = clockIn;
      rec.clockOut = clockOut;
      rec.editedBy = me!.name;
      attendance[key] = rec;
    }
    _log('Betulkan kehadiran', '${nameOf(empId)} · $date · ${clockIn ?? '—'} → ${clockOut ?? '—'}');
    await _commit();
    return null;
  }

  /// Status of one employee on one day, for the HR attendance board.
  DayStatus dayStatus(Employee e, String date) {
    final rec = attendanceOn(e.id, date);
    if (rec?.clockIn != null) {
      return isLate(rec!) ? DayStatus.late : DayStatus.present;
    }
    if (onLeave(date).any((r) => r.empId == e.id)) return DayStatus.onLeave;
    if (shiftFor(e.id, date) == null) return DayStatus.restDay;
    if (date.compareTo(ymd(now)) > 0) return DayStatus.upcoming;
    return DayStatus.absent;
  }

  /// Dates the owner should not miss in the next [days] days (and anything
  /// already overdue in the last 7): probation and contract ends, birthdays,
  /// work anniversaries.
  List<Reminder> reminders({int days = 30}) {
    final today = DateTime(now.year, now.month, now.day);
    final out = <Reminder>[];
    void add(String? ymdStr, String title, Employee e, String tone) {
      if (ymdStr == null) return;
      final d = parseYmd(ymdStr);
      final diff = d.difference(today).inDays;
      if (diff >= -7 && diff <= days) out.add(Reminder(date: d, title: title, empId: e.id, tone: diff < 0 ? 'bad' : tone));
    }

    DateTime nextYearly(int month, int day) {
      final d = DateTime(today.year, month, day);
      return d.isBefore(today) ? DateTime(today.year + 1, month, day) : d;
    }

    for (final e in activeEmployees) {
      add(e.probationEnd, 'Tamat percubaan ${e.firstName}', e, 'warn');
      add(e.contractEnd, 'Kontrak ${e.firstName} tamat', e, 'warn');
      final b = e.birthDate;
      if (b != null) {
        final d = nextYearly(b.month, b.day);
        if (d.difference(today).inDays <= 14) out.add(Reminder(date: d, title: 'Hari jadi ${e.firstName}', empId: e.id));
      }
      final j = e.joinDate;
      final a = nextYearly(j.month, j.day);
      final years = a.year - j.year;
      if (years > 0 && a.difference(today).inDays <= 14) {
        out.add(Reminder(date: a, title: '$years tahun ${e.firstName} bersama syarikat', empId: e.id));
      }
    }
    for (final e in belowStatutoryLeave()) {
      out.add(Reminder(date: today, title: 'Cuti ${e.firstName} bawah minimum Akta Kerja', empId: e.id, tone: 'warn'));
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }

  Future<void> setOffice(double lat, double lng) async {
    if (!isAdmin) return;
    _log('Tetapkan lokasi kedai', '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}');
    settings.officeLat = lat;
    settings.officeLng = lng;
    await _commit();
  }

  /// Returns null on success, or why the request was refused.
  Future<String?> submitLeave({
    required String type,
    required String from,
    required String to,
    String? half,
    String note = '',
    String? mc,
  }) async {
    if (to.compareTo(from) < 0) return 'Tarikh akhir sebelum tarikh mula.';
    if (mcLeaveTypes.contains(type) && (mc == null || mc.isEmpty)) return 'Sila lampirkan MC (gambar atau PDF).';
    final days = leaveDays(from, to, from == to ? half : null);
    if (days <= 0) return 'Tiada hari bekerja dalam tarikh ini.';
    if (overlappingLeave(me!.id, from, to) != null) return 'Anda sudah ada cuti yang bertindih dengan tarikh ini.';
    final avail = availableLeave(me!.id, type, year: int.parse(from.substring(0, 4)));
    if (type == 'Cuti Tahunan' && avail != null && avail - days < 0) return 'Baki cuti tahunan tidak mencukupi.';
    requests.add(HrRequest(
      id: _id(),
      kind: ReqKind.leave,
      empId: me!.id,
      createdAt: now,
      leaveType: type,
      from: from,
      to: to,
      halfDay: from == to ? half : null,
      days: leaveDays(from, to, half),
      note: note,
      receipt: mcLeaveTypes.contains(type) ? mc : null,
    ));
    await _commit();
    return null;
  }

  Future<void> submitClaim({
    required String category,
    required String date,
    required double amount,
    String note = '',
    String? receipt,
  }) async {
    if (amount <= 0 || amount > 50000) return;
    requests.add(HrRequest(
      id: _id(),
      kind: ReqKind.claim,
      empId: me!.id,
      createdAt: now,
      category: category,
      date: date,
      amount: amount,
      note: note,
      receipt: receipt,
    ));
    await _commit();
  }

  Future<void> submitOvertime({
    required String date,
    required double hours,
    required double rate,
    String note = '',
  }) async {
    if (hours <= 0 || hours > 12) return;
    requests.add(HrRequest(
      id: _id(),
      kind: ReqKind.overtime,
      empId: me!.id,
      createdAt: now,
      date: date,
      hours: hours,
      rate: rate,
      note: note,
    ));
    await _commit();
  }

  Future<void> withdraw(String id) async {
    requests.removeWhere((r) => r.id == id && r.empId == me?.id && r.status == ReqStatus.pending);
    await _commit();
  }

  /// Approve or reject. Returns null on success, or why it was refused.
  Future<String?> decide(String id, ReqStatus status, {String note = ''}) async {
    if (!isAdmin) return 'Hanya pengurus boleh membuat keputusan.';
    final r = requests.firstWhere((r) => r.id == id);
    if (r.empId == me!.id) return 'Permohonan anda sendiri perlu diputuskan oleh pengurus lain.';
    if (r.status != ReqStatus.pending) return 'Permohonan ini sudah diputuskan.';
    r.status = status;
    r.decidedAt = now;
    r.decisionNote = note.trim();
    r.payMonth = null;
    if (status == ReqStatus.approved && _affectsPay(r)) {
      // Pay it in the first month that is still open.
      var pm = payMonthOf(r);
      while (payrun(pm) != null) {
        pm = addMonths(pm, 1);
      }
      if (pm != payMonthOf(r)) r.payMonth = pm;
    }
    _log(status == ReqStatus.approved ? 'Lulus ${r.kind.label.toLowerCase()}' : 'Tolak ${r.kind.label.toLowerCase()}',
        '${nameOf(r.empId)} · ${_reqSummary(r)}${r.decisionNote.isNotEmpty ? ' · "${r.decisionNote}"' : ''}');
    await _commit();
    return null;
  }

  bool _affectsPay(HrRequest r) =>
      r.kind == ReqKind.claim || r.kind == ReqKind.overtime || (r.kind == ReqKind.leave && r.leaveType == 'Cuti Tanpa Gaji');

  /// Undo a decision made by mistake (the request goes back to pending).
  /// Refused once the pay it affected has been finalised.
  Future<String?> undoDecision(String id) async {
    if (!isAdmin) return 'Hanya pengurus boleh membuat keputusan.';
    final r = requests.firstWhere((r) => r.id == id);
    if (r.status == ReqStatus.approved && _affectsPay(r) && payrun(payMonthOf(r)) != null) {
      return 'Sudah dibayar dalam gaji ${monthLabel(payMonthOf(r))}. Buka semula gaji itu dahulu.';
    }
    r.status = ReqStatus.pending;
    r.decidedAt = null;
    r.decisionNote = '';
    r.payMonth = null;
    _log('Batal keputusan ${r.kind.label.toLowerCase()}', '${nameOf(r.empId)} · ${_reqSummary(r)}');
    await _commit();
    return null;
  }

  String _reqSummary(HrRequest r) => switch (r.kind) {
        ReqKind.leave => '${r.leaveType} ${r.from}${r.to != r.from ? ' – ${r.to}' : ''}',
        ReqKind.claim => 'RM ${r.amount.toStringAsFixed(2)} ${r.category}',
        ReqKind.overtime => '${r.hours} jam ${r.date}',
      };

  /// Approved plus pending overtime hours in a month (Employment Act cap: 104).
  double overtimeHours(String empId, String month) => requests
      .where((r) =>
          r.kind == ReqKind.overtime &&
          r.empId == empId &&
          r.status != ReqStatus.rejected &&
          (r.date ?? '').startsWith(month))
      .fold(0.0, (s, r) => s + r.hours);

  static const overtimeCapHours = 104.0;

  /// A finalised month later than [month] in the same year, if any. PCB of
  /// each month depends on the months before it, so months close in order.
  String? _laterFinalised(String month) => payruns
      .map((p) => p.month)
      .where((m) => m.substring(0, 4) == month.substring(0, 4) && m.compareTo(month) > 0)
      .fold<String?>(null, (a, m) => a == null || m.compareTo(a) > 0 ? m : a);

  /// Returns null on success, or why the month cannot be finalised.
  Future<String?> finalizePayroll(String month) async {
    if (!isAdmin) return 'Hanya pengurus boleh memuktamadkan gaji.';
    final later = _laterFinalised(month);
    if (later != null) return 'Gaji ${monthLabel(later)} sudah dimuktamadkan. Buka semula bulan itu dahulu supaya PCB dikira mengikut turutan.';
    payruns.removeWhere((p) => p.month == month);
    final lines = draftLines(month);
    payruns.add(PayRun(month: month, createdAt: now, lines: lines));
    _log('Muktamadkan gaji', '$month · ${lines.length} pekerja');
    await _commit();
    return null;
  }

  PayAdjustment adjustmentFor(String month, String empId) =>
      adjustments['${month}_$empId'] ?? PayAdjustment();

  Future<String?> setAdjustment(String month, String empId, PayAdjustment a) async {
    if (!isAdmin) return 'Hanya pengurus boleh mengubah gaji.';
    if (payrun(month) != null) return 'Gaji bulan ini sudah dimuktamadkan. Buka semula dahulu.';
    for (final v in [a.bonus, a.commission, a.extraAllowance, a.otherDeduction]) {
      if (v < 0 || v > 100000) return 'Nilai tidak sah.';
    }
    final key = '${month}_$empId';
    if (a.isEmpty) {
      adjustments.remove(key);
    } else {
      adjustments[key] = a;
    }
    _log('Pelarasan gaji', '${nameOf(empId)} · $month · bonus ${a.bonus.toStringAsFixed(2)}, '
        'komisen ${a.commission.toStringAsFixed(2)}, elaun ${a.extraAllowance.toStringAsFixed(2)}, '
        'potongan ${a.otherDeduction.toStringAsFixed(2)}');
    await _commit();
    return null;
  }

  /// Year-to-date totals per employee from finalised payroll, for Borang EA.
  List<({Employee? emp, String name, String ic, double gross, double epf, double socso, double eis, double pcb, int months})>
      yearTotals(int year) {
    final acc = <String, Map<String, double>>{};
    final names = <String, (String, String)>{};
    for (final p in payruns.where((p) => p.month.startsWith('$year-'))) {
      for (final l in p.lines) {
        final m = acc.putIfAbsent(l.empId, () => {'gross': 0, 'epf': 0, 'socso': 0, 'eis': 0, 'pcb': 0, 'n': 0});
        m['gross'] = m['gross']! + l.gross;
        m['epf'] = m['epf']! + l.epfEe;
        m['socso'] = m['socso']! + l.socsoEe + l.skbbkEe;
        m['eis'] = m['eis']! + l.eisEe;
        m['pcb'] = m['pcb']! + l.pcb;
        m['n'] = m['n']! + 1;
        names[l.empId] = (l.name, l.ic);
      }
    }
    return [
      for (final e in acc.entries)
        (
          emp: employeeById(e.key),
          name: names[e.key]!.$1,
          ic: names[e.key]!.$2,
          gross: round2(e.value['gross']!),
          epf: round2(e.value['epf']!),
          socso: round2(e.value['socso']!),
          eis: round2(e.value['eis']!),
          pcb: round2(e.value['pcb']!),
          months: e.value['n']!.toInt(),
        )
    ]..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Returns null on success, or why the month cannot be reopened.
  Future<String?> reopenPayroll(String month) async {
    if (!isAdmin) return 'Hanya pengurus boleh membuka semula gaji.';
    final later = _laterFinalised(month);
    if (later != null) return 'Buka semula gaji ${monthLabel(later)} dahulu (PCB bulan kemudian bergantung pada bulan ini).';
    payruns.removeWhere((p) => p.month == month);
    _log('Buka semula gaji', month);
    await _commit();
    return null;
  }

  Future<void> saveEmployee(Employee e) async {
    if (!isAdmin) return;
    final i = employees.indexWhere((x) => x.id == e.id);
    if (i >= 0) {
      final old = employees[i];
      final changes = <String>[
        if (old.salary != e.salary) 'gaji ${old.salary.toStringAsFixed(2)} → ${e.salary.toStringAsFixed(2)}',
        if (old.allowance != e.allowance) 'elaun ${old.allowance.toStringAsFixed(2)} → ${e.allowance.toStringAsFixed(2)}',
        if (old.bankAcc != e.bankAcc) 'akaun bank ditukar',
        if (old.active != e.active) e.active ? 'diaktifkan semula' : 'ditanda berhenti',
      ];
      if (old.isAdmin && !e.isAdmin && old.id == me!.id) e.isAdmin = true; // cannot demote yourself
      if (old.id == me!.id && !e.active) {
        e.active = true; // cannot mark yourself as left (would lock the company out)
        e.lastDay = null;
      }
      if (old.isAdmin != e.isAdmin) changes.add(e.isAdmin ? 'dilantik pengurus' : 'akses pengurus ditarik');
      // Keep credentials and consent; the form never edits them.
      e
        ..pinHash = old.pinHash
        ..pinSalt = old.pinSalt
        ..consentAt = old.consentAt
        ..photo = old.photo;
      employees[i] = e;
      _log('Kemas kini pekerja', [e.name, ...changes].join(' · '));
    } else {
      employees.add(e);
      _log('Tambah pekerja', '${e.name} · gaji ${e.salary.toStringAsFixed(2)}');
    }
    await _commit();
  }

  String newEmployeeId() => 'e${_id()}';

  Future<void> postAnnouncement(String title, String body, bool pinned, {String? branchId}) async {
    if (!isAdmin) return;
    _log('Terbit pengumuman', branchId == null ? title : '$title (${settings.branchById(branchId).name})');
    announcements.add(Announcement(id: _id(), title: title, body: body, createdAt: now, pinned: pinned, branchId: branchId));
    await _commit();
  }

  Future<void> updateSettings(CompanySettings s) async {
    if (!isAdmin) return;
    settings = s;
    _log('Kemas kini tetapan',
        'mula ${s.startTime} · radius ${s.radiusM.round()} m · selfie ${s.requireSelfie ? 'wajib' : 'tidak wajib'}');
    await _commit();
  }

  Future<void> resetDemo() async {
    if (!isDemo) return; // never wipe a real company from the sign-in screen
    branchFilter = null;
    _seed();
    audit = [];
    adjustments = {};
    seenUpTo = {};
    failedPins = {};
    lockedUntil = {};
    currentUserId = null;
    await _commit();
  }

  // ---------------------------------------------------------------- persistence
  Future<void> _commit() async {
    notifyListeners();
    if (online) {
      _localVersion++;
      _queuePush();
      await _saveDevice();
      return;
    }
    await _save();
  }

  Future<void> load() async {
    if (online) {
      await _loadOnline();
      loaded = true;
      notifyListeners();
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) {
      _seed();
      await _save();
    } else {
      try {
        _fromJson(jsonDecode(raw));
      } catch (e) {
        // Keep the unreadable data instead of overwriting it with the demo.
        backupKey = '${_key}_rosak_${now.toIso8601String()}';
        await prefs.setString(backupKey!, raw);
        loadError = 'Data dalam peranti ini tidak dapat dibaca ($e). Salinan disimpan; data contoh dimuatkan.';
        _seed();
      }
    }
    // Sign-ins expire, and staff who have left are signed out.
    final since = signedInAt == null ? null : DateTime.tryParse(signedInAt!);
    if (currentUserId != null &&
        (since == null || now.difference(since).inHours >= sessionHours || me == null || !me!.active)) {
      currentUserId = null;
      signedInAt = null;
    }
    if (branchFilter != null && !settings.branches.any((b) => b.id == branchFilter)) branchFilter = null;
    loaded = true;
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(_toJson()));
    } catch (_) {
      // Storage unavailable (tests, private browsing): keep working in memory.
    }
  }

  Map<String, dynamic> _toJson() => {
        'employees': employees.map((e) => e.toJson()).toList(),
        'requests': requests.map((e) => e.toJson()).toList(),
        'attendance': attendance.values.map((e) => e.toJson()).toList(),
        'announcements': announcements.map((e) => e.toJson()).toList(),
        'payruns': payruns.map((e) => e.toJson()).toList(),
        'settings': settings.toJson(),
        'audit': audit.map((a) => a.toJson()).toList(),
        'failedPins': failedPins,
        'lockedUntil': lockedUntil,
        'seenUpTo': seenUpTo,
        'themeChoice': themeChoice,
        'toursSeen': toursSeen.toList(),
        'payslipsSeen': payslipsSeen.toList(),
        'roster': roster,
        'jobs': jobs.map((j) => j.toJson()).toList(),
        'adjustments': adjustments.map((k, v) => MapEntry(k, v.toJson())),
        'currentUserId': currentUserId,
        'signedInAt': signedInAt,
        'isDemo': isDemo,
      };

  void _fromJson(Map<String, dynamic> j) {
    List<Map<String, dynamic>> list(String k) =>
        (j[k] as List? ?? []).map((e) => Map<String, dynamic>.from(e)).toList();
    employees = list('employees').map(Employee.fromJson).toList();
    requests = list('requests').map(HrRequest.fromJson).toList();
    attendance = {
      for (final a in list('attendance').map(AttendanceRecord.fromJson)) a.key: a,
    };
    announcements = list('announcements').map(Announcement.fromJson).toList();
    payruns = list('payruns').map(PayRun.fromJson).toList();
    settings = CompanySettings.fromJson(Map<String, dynamic>.from(j['settings'] ?? {}));
    audit = list('audit').map(AuditEntry.fromJson).toList();
    failedPins = Map<String, int>.from(j['failedPins'] ?? {});
    lockedUntil = Map<String, String>.from(j['lockedUntil'] ?? {});
    seenUpTo = Map<String, String>.from(j['seenUpTo'] ?? {});
    themeChoice = j['themeChoice'] ?? 'system';
    toursSeen = {...(j['toursSeen'] as List? ?? []).cast<String>()};
    payslipsSeen = {...(j['payslipsSeen'] as List? ?? []).cast<String>()};
    roster = Map<String, String>.from(j['roster'] ?? {});
    jobs = list('jobs').map(Job.fromJson).toList();
    adjustments = (j['adjustments'] as Map? ?? {})
        .map((k, v) => MapEntry(k as String, PayAdjustment.fromJson(Map<String, dynamic>.from(v))));
    currentUserId = j['currentUserId'];
    signedInAt = j['signedInAt'];
    // Data saved before this flag: the example company has the 'admin' id.
    isDemo = j['isDemo'] ?? employees.any((e) => e.id == 'admin');
  }

  /// Example company so every screen has something to show on first launch.
  /// "Set semula data demo" in Profil restores it.
  void seedForTest() {
    _seed();
    toursSeen = {for (final e in employees) e.id};
  }

  void _seed() {
    isDemo = true;
    settings = CompanySettings(shifts: [
      Shift(id: 'kahwin', name: 'Kahwin', start: '07:00', end: '23:00'),
      Shift(id: 'petang', name: 'Petang', start: '13:00', end: '22:00'),
    ], branches: [
      Branch(id: 'b1', name: 'Cawangan Utama'),
      Branch(id: 'b2', name: 'Cawangan Kedua'),
    ]);
    roster = {};
    jobs = [];
    final t = now;
    employees = [
      Employee(
        id: 'admin', name: 'Nurul Huda Ismail', position: 'Pengurus HR', dept: 'Sumber Manusia',
        email: 'nurul@contoh.my', joinDate: DateTime(2018, 4, 2), salary: 7200, allowance: 300,
        ic: '880412-10-5566', bank: 'Maybank', bankAcc: '5140 2233 8890',
        leaveAnnual: 16, leaveMedical: 22, isAdmin: true,
      ),
      Employee(
        id: 'e1', name: 'Aisyah Rahman', position: 'Pengurus Operasi', dept: 'Operasi',
        email: 'aisyah@contoh.my', phone: '012-345 6789', joinDate: DateTime(2019, 3, 1),
        salary: 6500, allowance: 300, ic: '920315-10-5522', bank: 'Maybank', bankAcc: '5140 1234 5678',
        leaveAnnual: 16, leaveMedical: 22,
      ),
      Employee(
        id: 'e2', name: 'Hafiz Kamal', position: 'Eksekutif Akaun', dept: 'Kewangan',
        email: 'hafiz@contoh.my', phone: '013-222 3344', joinDate: DateTime(2023, 6, 12),
        salary: 3800, ic: '970822-14-6631', bank: 'CIMB', bankAcc: '8001 234 567',
        leaveAnnual: 12, leaveMedical: 18,
      ),
      Employee(
        id: 'e3', name: 'Mei Ling Tan', position: 'Juruteknik', dept: 'Operasi',
        email: 'meiling@contoh.my', phone: '016-778 8990', joinDate: DateTime(2025, 2, 3),
        salary: 2800, allowance: 150, ic: '990105-07-4410', bank: 'Bank Islam', bankAcc: '1203 4010 5566',
        branchId: 'b2',
      ),
      Employee(
        id: 'e4', name: 'Arun Kumar', position: 'Eksekutif Jualan', dept: 'Jualan',
        email: 'arun@contoh.my', phone: '017-552 1180', joinDate: DateTime(2021, 9, 15),
        salary: 4200, allowance: 400, ic: '940728-08-6013', bank: 'Public Bank', bankAcc: '3198 7765 01',
        leaveAnnual: 12, leaveMedical: 18, branchId: 'b2',
      ),
    ];

    // Ten working days of attendance, today only for some staff.
    attendance = {};
    final rnd = math.Random(7);
    var d = t.subtract(const Duration(days: 35)); // a full month for the summary
    while (!d.isAfter(t)) {
      if (isWorkday(d)) {
        for (final e in employees) {
          final isToday = ymd(d) == ymd(t);
          if (isToday && (e.id == 'e2' || e.id == 'e1' || t.hour < 8)) continue;
          final lateMin = rnd.nextInt(10) == 0 ? 10 + rnd.nextInt(25) : -rnd.nextInt(20);
          final inT = DateTime(d.year, d.month, d.day, 9).add(Duration(minutes: lateMin));
          final outT = DateTime(d.year, d.month, d.day, 18).add(Duration(minutes: rnd.nextInt(25) - (rnd.nextInt(12) == 0 ? 40 : 0)));
          const devices = {
            'admin': 'iPhone 15',
            'e1': 'Samsung SM-A556E',
            'e2': 'iPhone 14 Plus',
            'e3': 'Xiaomi Redmi Note 13',
            'e4': 'OPPO CPH2591',
          };
          PunchMark mark(DateTime at) => PunchMark(
                time: hm(at),
                lat: 6.1180 + (rnd.nextDouble() - .5) * .0006,
                lng: 102.2420 + (rnd.nextDouble() - .5) * .0006,
                accuracy: 8 + rnd.nextInt(20).toDouble(),
                address: 'Jalan Kuala Krai, Kampung Sireh, Kota Bharu, Kelantan, 15050',
                device: devices[e.id],
              );
          attendance['${e.id}_${ymd(d)}'] = AttendanceRecord(
            empId: e.id,
            date: ymd(d),
            clockIn: hm(inT),
            clockOut: isToday ? null : hm(outT),
            inMark: mark(inT),
            outMark: isToday ? null : mark(outT),
            breaks: isToday ? [] : [BreakSession(label: 'Rehat makan & solat', start: '13:0${rnd.nextInt(9)}', end: '14:0${rnd.nextInt(9)}')],
          );
        }
      }
      d = d.add(const Duration(days: 1));
    }

    String day(int offset) => ymd(t.add(Duration(days: offset)));
    DateTime ago(int days) => t.subtract(Duration(days: days));
    requests = [
      HrRequest(id: 'r1', kind: ReqKind.leave, empId: 'e2', createdAt: ago(1), leaveType: 'Cuti Tahunan',
          from: day(3), to: day(5), days: workdays(day(3), day(5)), note: 'Balik kampung'),
      HrRequest(id: 'r2', kind: ReqKind.claim, empId: 'e3', createdAt: ago(2), category: 'Tol & Parkir',
          date: day(-3), amount: 42, note: 'Servis pelanggan di Klang'),
      HrRequest(id: 'r3', kind: ReqKind.overtime, empId: 'e3', createdAt: ago(4), date: day(-5), hours: 4,
          rate: 2, note: 'Penyelenggaraan mesin', status: ReqStatus.approved, decidedAt: ago(3)),
      HrRequest(id: 'r4', kind: ReqKind.claim, empId: 'e1', createdAt: ago(6), category: 'Perjalanan / Minyak',
          date: day(-7), amount: 186.40, note: 'Lawatan tapak Shah Alam', status: ReqStatus.approved, decidedAt: ago(5)),
      HrRequest(id: 'r5', kind: ReqKind.leave, empId: 'e1', createdAt: ago(20), leaveType: 'Cuti Sakit',
          from: day(-18), to: day(-18), days: 1, note: 'Demam', status: ReqStatus.approved, decidedAt: ago(18)),
      HrRequest(id: 'r6', kind: ReqKind.leave, empId: 'e4', createdAt: ago(0), leaveType: 'Cuti Tahunan',
          from: day(1), to: day(1), days: 0.5, halfDay: 'pm', note: 'Urusan bank'),
    ];

    announcements = [
      Announcement(id: 'a1', title: 'Gaji dikreditkan pada 28 haribulan', pinned: true, createdAt: ago(3),
          body: 'Sila hantar tuntutan bulan ini sebelum 25 haribulan supaya dibayar bersama gaji.'),
      Announcement(id: 'a2', title: 'Latihan keselamatan kebakaran', createdAt: ago(8),
          body: 'Semua staf diminta berkumpul di lobi pada Jumaat ini jam 3 petang.'),
    ];

    // Demo PIN for every sample account; change it under Profil.
    for (final e in employees) {
      _setPin(e, demoPin);
    }
    employees.firstWhere((e) => e.id == 'e3').probationEnd = day(12);
    employees.firstWhere((e) => e.id == 'e4').contractEnd = day(25);

    // Next weekend: a wedding shoot for two staff, a day off in lieu after it.
    var sat = DateTime(t.year, t.month, t.day);
    while (sat.weekday != DateTime.saturday) {
      sat = sat.add(const Duration(days: 1));
    }
    for (final id in ['e3', 'e4']) {
      roster['${id}_${ymd(sat)}'] = 'kahwin';
      roster['${id}_${ymd(sat.add(const Duration(days: 1)))}'] = 'kahwin';
      roster['${id}_${ymd(sat.add(const Duration(days: 2)))}'] = 'off';
    }
    roster['e1_${ymd(sat)}'] = 'petang';

    final prev = addMonths(ym(t), -1);
    String inMonth(String m, int d) => '$m-${two(d)}';
    final cur = ym(t);
    jobs = [
      Job(id: 'j1', date: inMonth(prev, 7), title: 'Kahwin Farah & Danish (Pengkalan Chepa)', typeId: 'kahwin',
          staff: {'e3': 150, 'e4': 150}, createdAt: ago(40)),
      Job(id: 'j2', date: inMonth(prev, 21), title: 'Majlis hari jadi Syarikat Ikhlas', typeId: 'event',
          staff: {'e4': 100}, createdAt: ago(28)),
      Job(id: 'j3', date: inMonth(cur, 1), title: 'Kahwin Nadia & Irfan (Kota Bharu)', typeId: 'kahwin',
          staff: {'e3': 150, 'e1': 150}, createdAt: ago(t.day - 1)),
      Job(id: 'j4', date: inMonth(cur, 8), title: 'Sesi studio keluarga Haji Zaki', typeId: 'studio',
          staff: {'e3': 30}, createdAt: ago(math.max(0, t.day - 8))),
      Job(id: 'j5', date: inMonth(cur, math.min(t.day, 15)), title: 'Edit album Nadia & Irfan', typeId: 'album',
          staff: {'e2': 50}, createdAt: ago(1)),
    ];

    payruns = [
      PayRun(
        month: prev,
        createdAt: ago(t.day + 2),
        lines: employees.where((e) => e.salary > 0).map((e) => computeLine(e, prev)).toList(),
      ),
    ];
  }
}

class MonthSummary {
  int workdays = 0, present = 0, leave = 0, earlyLeave = 0, outside = 0;
  int lateMinutes = 0, workedMinutes = 0;
  final List<String> lateDays = [], absentDays = [];

  int get late => lateDays.length;
  int get absent => absentDays.length;
}

class Reminder {
  const Reminder({required this.date, required this.title, this.empId, this.tone = 'mute'});
  final DateTime date;
  final String title;
  final String? empId;
  final String tone;
}

enum DayStatus { present, late, onLeave, absent, restDay, upcoming }

extension DayStatusLabel on DayStatus {
  String get label => switch (this) {
        DayStatus.present => 'Hadir',
        DayStatus.late => 'Lewat',
        DayStatus.onLeave => 'Bercuti',
        DayStatus.absent => 'Tiada rekod',
        DayStatus.restDay => 'Hari rehat',
        DayStatus.upcoming => '—',
      };
  String get tone => switch (this) {
        DayStatus.present => 'ok',
        DayStatus.late => 'warn',
        DayStatus.absent => 'bad',
        _ => 'mute',
      };
}

/// Great-circle distance in metres.
double haversineM(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * math.pi / 180;
  final dLat = rad(lat2 - lat1), dLng = rad(lng2 - lng1);
  final a = math.sin(dLat / 2) * math.sin(dLat / 2) +
      math.cos(rad(lat1)) * math.cos(rad(lat2)) * math.sin(dLng / 2) * math.sin(dLng / 2);
  return 2 * r * math.asin(math.sqrt(a));
}

/// Makes the store available to every widget below it and rebuilds them
/// when it changes.
class StoreScope extends InheritedNotifier<HrStore> {
  const StoreScope({super.key, required HrStore store, required super.child})
      : super(notifier: store);

  static HrStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}
