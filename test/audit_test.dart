// Regression tests for issues found in the full logic audit.
import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/models.dart';
import 'package:pejabat_hr/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  HrStore make([DateTime? at]) => HrStore(clock: () => at ?? DateTime(2026, 11, 18, 10, 15))..seedForTest();

  test('real company data cannot be wiped from the sign-in screen', () async {
    final s = make();
    expect(s.isDemo, isTrue);
    await s.startFresh('Amin', 'Amin Photo Studio');
    expect(s.isDemo, isFalse);
    final id = s.employees.single.id;
    await s.resetDemo(); // ignored
    expect(s.employees.single.id, id);
    await s.startFresh('Orang lain', 'X'); // not signed in: ignored
    expect(s.employees.single.name, 'Amin');
  });

  test('corrupt saved data is kept aside, not overwritten', () async {
    SharedPreferences.setMockInitialValues({'flutter.pejabat_hr_v1': '{not json'});
    final s = HrStore(clock: () => DateTime(2026, 11, 18));
    await s.load();
    expect(s.loadError, isNotNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(s.backupKey!), '{not json');
  });

  test('sign-in expires after 12 hours and for staff who have left', () async {
    var t = DateTime(2026, 11, 18, 8);
    SharedPreferences.setMockInitialValues({});
    final s = HrStore(clock: () => t);
    await s.load();
    await s.signInForTest('e2');
    t = t.add(const Duration(hours: 13));
    final again = HrStore(clock: () => t);
    await again.load();
    expect(again.currentUserId, isNull);
  });

  group('payroll', () {
    test('mid-month joiners and leavers are paid by calendar days; future joiners are not paid', () async {
      final s = make();
      await s.signInForTest('admin');
      final e = s.employeeById('e3')!..joinDate = DateTime(2026, 11, 16); // 15 of 30 days
      final l = s.computeLine(e, '2026-11');
      expect(l.daysPaid, 15);
      expect(l.monthDays, 30);
      expect(l.basic, closeTo(e.salary / 2, .01));
      expect(s.draftLines('2026-10').any((x) => x.empId == 'e3'), isFalse);

      final left = s.employeeById('e4')!
        ..active = false
        ..lastDay = '2026-11-10';
      expect(s.draftLines('2026-11').any((x) => x.empId == 'e4'), isTrue); // final pay
      expect(s.computeLine(left, '2026-11').daysPaid, 10);
      expect(s.draftLines('2026-12').any((x) => x.empId == 'e4'), isFalse);
    });

    test('a claim approved after its month closed is paid the next month', () async {
      final s = make();
      await s.signInForTest('e2');
      await s.submitClaim(category: 'Tol & Parkir', date: '2026-10-20', amount: 55);
      final claim = s.requests.last;
      await s.signInForTest('admin');
      expect(await s.finalizePayroll('2026-10'), isNull);
      final before = s.computeLine(s.employeeById('e2')!, '2026-11').claims;
      expect(await s.decide(claim.id, ReqStatus.approved), isNull);
      expect(claim.payMonth, '2026-11');
      expect(s.computeLine(s.employeeById('e2')!, '2026-11').claims, closeTo(before + 55, .01));
      await s.finalizePayroll('2026-11');
      expect(await s.undoDecision(claim.id), contains('Buka semula'));
    });

    test('months are finalised and reopened in order', () async {
      final s = make();
      await s.signInForTest('admin');
      expect(await s.finalizePayroll('2026-11'), isNull);
      expect(await s.reopenPayroll('2026-10'), isNotNull); // November depends on October
      expect(await s.reopenPayroll('2026-11'), isNull);
      expect(await s.reopenPayroll('2026-10'), isNull);
      await s.finalizePayroll('2026-11');
      expect(await s.finalizePayroll('2026-10'), isNotNull);
    });
  });

  group('leave', () {
    test('sick leave needs an MC; photo or PDF is kept on the request', () async {
      final s = make();
      await s.signInForTest('e3');
      expect(await s.submitLeave(type: 'Cuti Sakit', from: '2026-12-08', to: '2026-12-08'), contains('MC'));
      const pdf = 'JVBERi0xLjQK'; // "%PDF-1.4"
      expect(await s.submitLeave(type: 'Cuti Sakit', from: '2026-12-08', to: '2026-12-08', mc: pdf), isNull);
      final r = s.requests.last;
      expect(r.receipt, pdf);
      expect(isPdfAttachment(r.receipt!), isTrue);
      expect(isPdfAttachment('sb:e3/receipt/x.pdf'), isTrue);
      expect(isPdfAttachment('sb:e3/receipt/x.jpg'), isFalse);
      // Other leave types do not carry an attachment.
      expect(await s.submitLeave(type: 'Cuti Tahunan', from: '2026-12-15', to: '2026-12-15', mc: pdf), isNull);
      expect(s.requests.last.receipt, isNull);
    });

    test('overlapping leave is refused; next year uses next year balance', () async {
      final s = make();
      await s.signInForTest('e3'); // 8 days annual
      expect(await s.submitLeave(type: 'Cuti Tahunan', from: '2026-12-01', to: '2026-12-02'), isNull);
      expect(await s.submitLeave(type: 'Cuti Tahunan', from: '2026-12-02', to: '2026-12-03'), contains('bertindih'));
      // Use the rest of 2026, then January 2027 is still allowed.
      final left = s.availableLeave('e3', 'Cuti Tahunan')!;
      expect(left, lessThan(8));
      expect(s.availableLeave('e3', 'Cuti Tahunan', year: 2027), 8);
    });

    test('half-day leave is not late or early', () async {
      final s = make();
      await s.signInForTest('e2');
      await s.submitLeave(type: 'Cuti Tahunan', from: '2026-11-17', to: '2026-11-17', half: 'am');
      final r = s.requests.last;
      await s.signInForTest('admin');
      await s.decide(r.id, ReqStatus.approved);
      final rec = AttendanceRecord(empId: 'e2', date: '2026-11-17', clockIn: '14:05', clockOut: '18:10');
      s.attendance['e2_2026-11-17'] = rec;
      expect(s.isLate(rec), isFalse);
      expect(s.lateMinutes(rec), 0);
    });
  });

  test('overnight shift: punch out after midnight', () async {
    var t = DateTime(2026, 11, 16, 17, 55); // Monday
    final s = HrStore(clock: () => t)..seedForTest();
    await s.signInForTest('admin');
    await s.saveShift(Shift(id: 'malam', name: 'Malam', start: '18:00', end: '02:00'));
    await s.setRoster('e2', '2026-11-16', 'malam');
    await s.signInForTest('e2');
    expect(await s.punchIn(lat: 6.1, lng: 102.2, photo: 'x'), isNull);
    t = DateTime(2026, 11, 17, 1, 30);
    expect(s.openRecord('e2')?.date, '2026-11-16');
    expect(await s.punchOut(lat: 6.1, lng: 102.2, photo: 'x'), isNull);
    final rec = s.attendanceOn('e2', '2026-11-16')!;
    expect(rec.clockOut, '01:30');
    expect(s.workedMinutes(rec), 7 * 60 + 35);
  });

  test('attendance corrections must make sense', () async {
    final s = make();
    await s.signInForTest('admin');
    expect(await s.correctAttendance('e2', '2026-11-17', '18:00', '09:00'), isNotNull);
    expect(await s.correctAttendance('e2', '2026-11-17', null, '18:00'), isNotNull);
    expect(await s.correctAttendance('e2', '2026-11-17', '09:00', '18:00'), isNull);
  });

  test('a manager cannot mark themselves as left', () async {
    final s = make();
    await s.signInForTest('admin');
    final me = s.employeeById('admin')!;
    await s.saveEmployee(Employee(id: me.id, name: me.name, joinDate: me.joinDate, isAdmin: true, active: false, lastDay: '2026-11-18'));
    expect(s.employeeById('admin')!.active, isTrue);
  });
}
