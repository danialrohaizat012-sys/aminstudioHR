import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/models.dart';
import 'package:pejabat_hr/services/staff_import.dart';
import 'package:pejabat_hr/store.dart';

void main() {
  // Saturday 21 Nov 2026 (the shop is open; closed on Friday).
  HrStore make() => HrStore(clock: () => DateTime(2026, 11, 21, 7, 50))..seedForTest(); // before anyone punched in

  test('settings saved before branches become the main branch', () {
    final s = CompanySettings.fromJson({'name': 'X', 'officeLat': 6.1, 'officeLng': 102.2, 'radiusM': 200});
    expect(s.branches.single.name, 'Cawangan Utama');
    expect(s.branches.single.lat, 6.1);
    expect(s.radiusM, 200);
    expect(s.multiBranch, isFalse);
    final round = CompanySettings.fromJson(s.toJson());
    expect(round.branches.single.lng, 102.2);
  });

  test('punch is checked against the nearest branch', () async {
    final s = make();
    await s.signInForTest('admin');
    s.settings.branches[0]
      ..lat = 6.1254
      ..lng = 102.2381;
    s.settings.branches[1]
      ..lat = 6.0400
      ..lng = 102.1300
      ..radiusM = 100;
    // At branch 2.
    final at2 = s.nearestBranch(6.0401, 102.1301)!;
    expect(at2.branch.id, 'b2');
    expect(at2.distance, lessThan(20));
    expect(s.outsideAt(6.0401, 102.1301), isFalse);
    // 300 m from branch 2, far from branch 1: outside, reason needed.
    expect(s.outsideAt(6.0427, 102.1300), isTrue);
    await s.signInForTest('e3');
    expect(await s.punchIn(lat: 6.0427, lng: 102.1300, photo: 'x'), contains('luar kawasan'));
    expect(await s.punchIn(lat: 6.0401, lng: 102.1301, photo: 'x'), isNull);
    expect(s.attendanceOn('e3', '2026-11-21')!.inMark!.branchId, 'b2');
  });

  test('staff, filters and removing a branch', () async {
    final s = make();
    await s.signInForTest('admin');
    expect(s.staffOf('b2').map((e) => e.id), containsAll(['e3', 'e4']));
    s.setBranchFilter('b2');
    expect(s.staffInFilter.every((e) => s.branchOf(e).id == 'b2'), isTrue);
    expect(s.inFilter('e1'), isFalse);
    expect(s.computeLine(s.employeeById('e3')!, '2026-11').branch, 'Cawangan Kedua');
    expect(await s.deleteBranch('b1'), isNotNull); // main branch stays
    expect(await s.deleteBranch('b2'), isNull);
    expect(s.settings.multiBranch, isFalse);
    expect(s.branchOf(s.employeeById('e3')!).id, 'b1');
    expect(s.branchFilter, isNull);
    expect(s.computeLine(s.employeeById('e3')!, '2026-11').branch, '');
  });

  test('understaffed days per branch', () async {
    final s = make();
    await s.signInForTest('admin');
    s.settings.branches[1].minStaff = 2; // e3 and e4 work here
    expect(s.understaffed('2026-11-30'), isEmpty);
    await s.signInForTest('e3');
    await s.submitLeave(type: 'Cuti Tahunan', from: '2026-11-30', to: '2026-11-30');
    final short = s.understaffed('2026-11-30');
    expect(short.single.branch.id, 'b2');
    expect(short.single.working, 1);
    expect(short.single.total, 2);
    expect(s.understaffed('2026-11-27'), isEmpty); // Friday: shop closed
  });

  test('announcements for one branch', () async {
    final s = make();
    await s.signInForTest('admin');
    await s.postAnnouncement('Mesyuarat cawangan 2', 'Isnin 9 pagi', false, branchId: 'b2');
    expect(s.announcementsFor(s.employeeById('e3')!).any((a) => a.title == 'Mesyuarat cawangan 2'), isTrue);
    expect(s.announcementsFor(s.employeeById('e1')!).any((a) => a.title == 'Mesyuarat cawangan 2'), isFalse);
  });

  test('import reads the Cawangan column', () {
    var n = 0;
    final rows = parseStaff(
      'Nama\tCawangan\tGaji\nAli\tcawangan kedua\t2000\nAbu\tTiada Ini\t2000\nAhmad\t\t2000\n',
      existing: [],
      today: DateTime(2026, 11, 21),
      newId: () => '${n++}',
      branches: {'cawangan utama': 'b1', 'cawangan kedua': 'b2'},
    );
    expect(rows[0].employee!.branchId, 'b2');
    expect(rows[1].problems.single, contains('Cawangan'));
    expect(rows[2].ok, isTrue);
    expect(rows[2].employee!.branchId, '');
  });
}
