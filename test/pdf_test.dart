import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/models.dart';
import 'package:pejabat_hr/screens/loan_documents.dart';
import 'package:pejabat_hr/services/pdf_documents.dart';
import 'package:pejabat_hr/services/pdf_reports.dart';
import 'package:pejabat_hr/store.dart';

/// Set PDF_OUT to a folder to keep the generated files for a visual check.
final out = Platform.environment['PDF_OUT'];
void keep(String name, List<int> bytes) {
  if (out != null) File('$out/$name').writeAsBytesSync(bytes);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  HrStore make() {
    final s = HrStore(clock: () => DateTime(2026, 11, 22, 10, 15))..seedForTest();
    s.settings
      ..regNo = '202301012345 (1501234-X)'
      ..address = 'Lot 123, Jalan Kuala Krai, 15050 Kota Bharu, Kelantan'
      ..phone = '09-748 1234'
      ..email = 'hr@contoh.my'
      ..epfNo = '012345678'
      ..socsoNo = 'E1234567890X'
      ..taxNo = 'E 1234567890'
      ..payDay = 7
      ..signatoryName = 'Amin bin Abdullah'
      ..signatoryTitle = 'Pemilik';
    return s;
  }

  PayslipDoc slip(HrStore s, String month, PayLine l, {bool english = false}) => PayslipDoc(
        company: s.settings,
        month: month,
        line: l,
        ytd: s.yearToDate(l.empId, month, current: l),
        payDate: s.payDateFor(month),
        generatedAt: s.now,
        english: english,
      );

  test('payslip, payroll and year PDFs are generated', () async {
    final s = make();
    final lines = s.draftLines('2026-11');
    final one = await payslipPdf(PdfKit.basic(), [slip(s, '2026-11', lines.first)]);
    expect(String.fromCharCodes(one.take(4)), '%PDF');
    final run = await payrollPdf(s.settings.name, '2026-11', lines, finalised: false);
    expect(String.fromCharCodes(run.take(4)), '%PDF');
    final y = s.yearTotals(2026);
    final year = await yearPdf(s.settings.name, 2026, [
      for (final r in y) (name: r.name, ic: r.ic, gross: r.gross, epf: r.epf, socso: r.socso, eis: r.eis, pcb: r.pcb, months: r.months)
    ]);
    expect(String.fromCharCodes(year.take(4)), '%PDF');
  });

  test('bundled fonts print any name; loan documents and password', () async {
    final s = make();
    await s.signInForTest('admin');
    final e = s.employeeById('e4')!
      ..name = 'Nurul ‘Ain binti Abd. Rahman'
      ..staffNo = 'AS-004'
      ..epfNo = '18765432'
      ..taxNo = 'IG 23456789010'
      ..taxCategory = 3
      ..children = 2;
    await s.finalizePayroll('2026-11');
    final kit = await loadPdfKit(s.settings);
    expect(kit.logo, isNotNull);
    final slips = s.payslipsOf(e.id);
    expect(slips.length, 2); // October (seed) and November

    final bm = await payslipPdf(kit, [for (final x in slips) slip(s, x.$1, x.$2)]);
    keep('slip-bm.pdf', bm);
    final en = await payslipPdf(kit, [slip(s, slips.first.$1, slips.first.$2, english: true)],
        password: payslipPassword(e.ic));
    expect(String.fromCharCodes(en), contains('/Encrypt'));
    keep('slip-en-locked.pdf', en);

    final avg = s.averageGross(e.id);
    expect(avg.months, 2);
    final letter = await employmentLetterPdf(kit,
        company: s.settings,
        employee: e,
        purpose: 'permohonan pinjaman perumahan',
        date: s.now,
        averageGross: avg.average,
        averageMonths: avg.months);
    keep('surat.pdf', letter);

    final ea = s.eaData(e.id, 2026)!;
    expect(ea.total, closeTo(slips.fold(0.0, (t, x) => t + x.$2.gross), .01));
    expect(ea.pcb, closeTo(slips.fold(0.0, (t, x) => t + x.$2.pcb), .01));
    keep('ea.pdf', await eaFormPdf(kit, s.settings, ea, date: s.now));
  });

  test('payslip notices and passwords', () async {
    final s = make();
    await s.signInForTest('admin');
    await s.finalizePayroll('2026-11');
    expect(s.unseenPayslip('e2'), '2026-11');
    await s.markPayslipSeen('e2', '2026-11');
    expect(s.unseenPayslip('e2'), isNull);
    expect(payslipPassword('940728-08-6013'), '086013');
    expect(payslipPassword(''), isNull);
    expect(whatsappNumber('012-345 6789'), '60123456789');
    expect(whatsappNumber('+60 11-2345 6789'), '601123456789');
    expect(whatsappNumber('abc'), isNull);
  });
}
