// End-to-end test of the shared version against the real Supabase project:
// a manager's phone and an employee's phone, each with its own store and
// session. Runs only with SUPABASE_E2E=1 and an EMPTY project (it creates a
// test company and deletes nothing; clean up with the SQL in the README).
//
//   SUPABASE_E2E=1 flutter test test/online/sync_e2e_test.dart
@Tags(['online'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/backend_config.dart';
import 'package:pejabat_hr/format.dart';
import 'package:pejabat_hr/models.dart';
import 'package:pejabat_hr/services/backend.dart';
import 'package:pejabat_hr/store.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient, AuthClientOptions;

class _Proxy extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)..findProxy = HttpClient.findProxyFromEnvironment;
}

const _pixel = 'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

HrStore phone() => HrStore(
      backend: SupabaseBackend(SupabaseClient(supabaseUrl, supabasePublishableKey,
          authOptions: const AuthClientOptions(autoRefreshToken: false))),
    );

void main() {
  final enabled = Platform.environment['SUPABASE_E2E'] == '1';

  test('manager and employee phones share one company', () async {
    HttpOverrides.global = _Proxy();
    final boss = phone();
    await boss.load();
    expect(boss.loadError, isNull);
    expect(boss.companyEmpty, isTrue, reason: 'project must be empty');

    // Manager sets up the company and adds an employee.
    expect(await boss.setUpCompany('Pengurus Ujian', 'Syarikat Ujian', '739154', setupCode: 'salah'), contains('Kod'));
    expect(await boss.setUpCompany('Pengurus Ujian', 'Syarikat Ujian', '739154',
        setupCode: Platform.environment['SETUP_CODE'] ?? ''), isNull);
    expect(boss.isAdmin, isTrue);
    final staff = Employee(id: 'eujian', name: 'Pekerja Ujian', joinDate: DateTime(2025, 1, 6), salary: 3000, ic: '990101-03-5555');
    await boss.saveEmployee(staff);
    await boss.postAnnouncement('Selamat datang', 'Sistem baharu', false);
    await boss.flush();
    expect(boss.syncError, isNull);

    // Employee's phone: name appears on the sign-in screen, needs a PIN.
    final worker = phone();
    await worker.load();
    expect(worker.employees.map((e) => e.id), contains('eujian'));
    expect(worker.needsPin('eujian'), isTrue);
    expect(await worker.createPin('eujian', '482916'), isNull);
    expect(worker.me?.name, 'Pekerja Ujian');
    expect(worker.isAdmin, isFalse);
    expect(worker.employeeById(boss.me!.id)!.salary, 0, reason: "manager's pay must not reach employees");
    expect(worker.announcements.single.title, 'Selamat datang');

    // Leave request travels to the manager and the decision comes back.
    final day = ymd(worker.now.add(const Duration(days: 9)));
    expect(await worker.submitLeave(type: 'Cuti Tahunan', from: day, to: day), isNull);
    await worker.flush();
    expect(worker.syncError, isNull);
    await boss.refresh();
    final req = boss.pending().single;
    expect(req.empId, 'eujian');
    expect(await boss.decide(req.id, ReqStatus.approved), isNull);
    await boss.flush();
    await worker.refresh();
    expect(worker.requestsOf('eujian').single.status, ReqStatus.approved);

    // Punch with a selfie: the photo goes to storage, the manager can see it.
    // A phone clock that is 3 hours wrong still punches at server time.
    expect(await worker.punchIn(lat: 6.1, lng: 102.2, photo: _pixel), isNull);
    await worker.flush();
    expect(worker.syncError, isNull, reason: worker.syncError);
    await boss.refresh();
    final rec = boss.attendanceOn('eujian', ymd(boss.now))!;
    expect(rec.inMark!.photo, startsWith('sb:'));
    expect(await ImageRefs.load(rec.inMark!.photo!), base64Decode(_pixel));

    // Payroll: the employee gets their own payslip only.
    final month = ym(boss.now);
    expect(await boss.finalizePayroll(month), isNull);
    await boss.flush();
    await worker.refresh();
    expect(worker.payslipsOf('eujian').single.$1, month);
    expect(worker.payruns.single.lines.map((l) => l.empId), ['eujian']);

    // The employee cannot change company data even by editing the store.
    worker.settings.name = 'Diubah pekerja';
    await worker.updateSettings(worker.settings); // refused locally (not admin)
    await boss.refresh();
    expect(boss.settings.name, 'Syarikat Ujian');

    // Clean up the test files through the Storage API (manager may delete).
    final files = (boss.backend! as SupabaseBackend).client.storage.from('files');
    final listed = await files.list(path: 'eujian/punch');
    await files.remove([for (final f in listed) 'eujian/punch/${f.name}']);

    await worker.signOut();
    await boss.signOut();
  }, skip: enabled ? false : 'set SUPABASE_E2E=1 to run against the live project', timeout: const Timeout(Duration(minutes: 3)));
}
