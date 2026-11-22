import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:flutter/services.dart' show rootBundle;
import 'package:printing/printing.dart';

import '../format.dart';
import '../models.dart';
import 'pdf_password.dart';

// The built-in PDF font covers Latin-1 only, so money uses a plain hyphen.
String _rm(double v) => rm(v).replaceAll('−', '-');

const _ink = PdfColor.fromInt(0xFF141414);
const _muted = PdfColor.fromInt(0xFF5F5F5F);
const _line = PdfColor.fromInt(0xFFDDDDDD);
const _yellow = PdfColor.fromInt(0xFFFFCE00);

pw.Widget _header(String company, String title, String subtitle) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Row(children: [
          pw.Container(width: 6, height: 28, color: _yellow),
          pw.SizedBox(width: 8),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(company.toUpperCase(), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
            pw.Text(title, style: const pw.TextStyle(fontSize: 10, color: _muted)),
          ]),
          pw.Spacer(),
          pw.Text(subtitle, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.SizedBox(height: 10),
        pw.Divider(color: _line),
      ],
    );

pw.Widget _row(String k, String v, {bool bold = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 3),
      child: pw.Row(children: [
        pw.Expanded(child: pw.Text(k, style: pw.TextStyle(fontWeight: bold ? pw.FontWeight.bold : null))),
        pw.Text(v, style: pw.TextStyle(fontWeight: bold ? pw.FontWeight.bold : null)),
      ]),
    );

/// Fonts and images shared by every generated PDF.
class PdfKit {
  PdfKit({required this.theme, this.logo, this.stamp, this.signature});

  final pw.ThemeData theme;
  final Uint8List? logo, stamp, signature;

  /// Built-in Helvetica (Latin-1 only). Tests and fallbacks use this; the app
  /// loads [loadPdfKit] so names with any character print correctly.
  factory PdfKit.basic() => PdfKit(theme: pw.ThemeData.base());
}

/// Inter (SIL Open Font Licence) from the app bundle, plus the company logo,
/// stamp and signature.
Future<PdfKit> loadPdfKit(CompanySettings c) async {
  Future<Uint8List?> asset(String path) async {
    try {
      return (await rootBundle.load(path)).buffer.asUint8List();
    } catch (_) {
      return null;
    }
  }

  Uint8List? b64(String? v) {
    if (v == null || v.isEmpty) return null;
    try {
      return base64Decode(v);
    } catch (_) {
      return null;
    }
  }

  final regular = await asset('assets/fonts/Inter_400Regular.ttf');
  final bold = await asset('assets/fonts/Inter_700Bold.ttf');
  final italic = await asset('assets/fonts/Inter_400Regular_Italic.ttf');
  final theme = regular == null || bold == null || italic == null
      ? pw.ThemeData.base()
      : pw.ThemeData.withFont(
          base: pw.Font.ttf(regular.buffer.asByteData()),
          bold: pw.Font.ttf(bold.buffer.asByteData()),
          italic: pw.Font.ttf(italic.buffer.asByteData()),
          boldItalic: pw.Font.ttf(bold.buffer.asByteData()),
        );
  return PdfKit(
    theme: theme,
    logo: await asset('assets/brand/logo_mark.png'),
    stamp: b64(c.stamp),
    signature: b64(c.signature),
  );
}

/// A new document; with [password] it is encrypted (PDF 1.4 cross-reference
/// table, as the standard security handler expects).
pw.Document _doc(PdfKit kit, {required String title, required String author, String? password}) {
  final doc = pw.Document(
    title: title,
    author: author,
    creator: 'Amin Studio HR',
    theme: kit.theme,
    version: password == null ? PdfVersion.pdf_1_5 : PdfVersion.pdf_1_4,
  );
  if (password != null && password.isNotEmpty) {
    doc.document.encryption = PdfPasswordEncryption(doc.document, userPassword: password);
  }
  return doc;
}

/// The password employees use to open their payslips: the last six digits of
/// their IC, or null when there is no IC on record.
String? payslipPassword(String ic) {
  final digits = ic.replaceAll(RegExp(r'\D'), '');
  return digits.length >= 6 ? digits.substring(digits.length - 6) : null;
}

/// Everything printed on one payslip.
class PayslipDoc {
  PayslipDoc({
    required this.company,
    required this.month,
    required this.line,
    required this.ytd,
    required this.payDate,
    required this.generatedAt,
    this.draft = false,
    this.english = false,
  });

  final CompanySettings company;
  final String month; // yyyy-mm
  final PayLine line;
  final ({double gross, double epf, double socso, double eis, double pcb, double zakat}) ytd;
  final DateTime payDate;
  final DateTime generatedAt;
  final bool draft;
  final bool english;

  /// Short code printed on the slip so a bank or the employer can check it
  /// against the payroll record: derived from the figures themselves.
  String get verification {
    final l = line;
    final raw = [month, l.empId, l.ic, l.gross, l.deductions, l.net, l.epfEe, l.pcb].join('|');
    final h = sha256.convert(utf8.encode(raw)).toString().toUpperCase();
    return '${h.substring(0, 4)}-${h.substring(4, 8)}-${h.substring(8, 12)}';
  }

  String get reference => 'SG-${month.replaceAll('-', '')}-${line.staffNo.isNotEmpty ? line.staffNo : line.empId.toUpperCase()}';
}

/// Money without the currency, for table cells: 2,500.00
String _n(double v) => _rm(v).replaceFirst('RM ', '');

String _dmy(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';

const _grey = PdfColor.fromInt(0xFFF3F3F1);

const _monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];

String _monthLabel(String ymKey, bool en) {
  if (!en) return monthLabel(ymKey);
  final p = ymKey.split('-');
  return '${_monthsEn[int.parse(p[1]) - 1]} ${p[0]}';
}

String _dateLabel(String ymdKey, bool en) {
  if (!en) return fmtDate(ymdKey);
  final d = parseYmd(ymdKey);
  return '${d.day} ${_monthsEn[d.month - 1].substring(0, 3)} ${d.year}';
}

String _num(double v) => v % 1 == 0 ? '${v.toInt()}' : v.toStringAsFixed(1);

/// One or more payslips (e.g. the last three months for a loan) in one A4
/// PDF, one page each. Written to the standard banks and financing officers
/// look for: employer identity and registration numbers, the employee's
/// statutory numbers, itemised earnings and deductions, net pay in figures
/// and words, employer contributions, year-to-date totals and leave.
Future<Uint8List> payslipPdf(PdfKit kit, List<PayslipDoc> slips, {String? password}) {
  final first = slips.first;
  final doc = _doc(kit,
      title: slips.length == 1
          ? 'Slip gaji ${first.line.name} ${monthLabel(first.month)}'
          : 'Slip gaji ${first.line.name} (${slips.length} bulan)',
      author: first.company.name,
      password: password);
  for (final d in slips) {
    doc.addPage(_payslipPage(kit, d));
  }
  return doc.save();
}

pw.Page _payslipPage(PdfKit kit, PayslipDoc d) {
  final l = d.line;
  final c = d.company;
  final en = d.english;
  String t(String ms, String eng) => en ? eng : ms;
  const label = pw.TextStyle(fontSize: 7.5, color: _muted);
  const value = pw.TextStyle(fontSize: 9);
  final bold = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);
  final head = pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: .4);
  const sub = pw.TextStyle(fontSize: 7, color: _muted);

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 5),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: 92, child: pw.Text(k, style: label)),
          pw.Expanded(child: pw.Text(v.isEmpty ? '-' : v, style: value)),
        ]),
      );

  pw.Widget headBar(String title, String second, {String? right}) => pw.Container(
        color: _grey,
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        child: pw.Row(children: [
          pw.Text(title, style: head),
          if (second.isNotEmpty) ...[pw.SizedBox(width: 4), pw.Text(second, style: sub)],
          if (right != null) ...[pw.Spacer(), pw.Text(right, style: head)],
        ]),
      );

  pw.Widget box(String title, String second, pw.Widget child) => pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          headBar(title, second),
          pw.Padding(padding: const pw.EdgeInsets.fromLTRB(8, 7, 8, 4), child: child),
        ]),
      );

  // Earnings and deductions, padded to the same height so totals line up.
  final earnings = <(String, double)>[
    (
      l.prorated
          ? t('Gaji pokok (${l.daysPaid}/${l.monthDays} hari)', 'Basic salary (${l.daysPaid}/${l.monthDays} days)')
          : t('Gaji pokok', 'Basic salary'),
      l.basic
    ),
    if (l.allowance > 0) (t('Elaun tetap', 'Fixed allowance'), l.allowance),
    if (l.otItems.isNotEmpty)
      for (final (rate, hours, amount) in l.otItems)
        (t('Kerja lebih masa ${_num(rate)}x (${_num(hours)} jam)', 'Overtime ${_num(rate)}x (${_num(hours)} h)'), amount)
    else if (l.overtime > 0)
      (t('Kerja lebih masa (${_num(l.otHours)} jam)', 'Overtime (${_num(l.otHours)} h)'), l.overtime),
    if (l.commission > 0) (t('Komisen', 'Commission'), l.commission),
    if (l.jobCommission > 0) (t('Komisen job (${l.jobCount} job)', 'Job commission (${l.jobCount} jobs)'), l.jobCommission),
    if (l.bonus > 0) (t('Bonus', 'Bonus'), l.bonus),
    if (l.extraAllowance > 0) (t('Elaun tambahan', 'Additional allowance'), l.extraAllowance),
    if (l.unpaidLeave > 0)
      (t('Potongan cuti tanpa gaji (${_num(l.unpaidDays)} hari)', 'Unpaid leave (${_num(l.unpaidDays)} days)'), -l.unpaidLeave),
  ];
  final deductions = <(String, double)>[
    (t('KWSP (bahagian pekerja)', 'EPF (employee)'), l.epfEe),
    (t('PERKESO (bahagian pekerja)', 'SOCSO (employee)'), l.socsoEe),
    if (l.skbbkEe > 0) (t('PERKESO LINDUNG 24 Jam (SKBBK)', 'SOCSO LINDUNG 24 Jam (SKBBK)'), l.skbbkEe),
    (t('SIP (bahagian pekerja)', 'EIS (employee)'), l.eisEe),
    (t('PCB / Potongan cukai bulanan', 'Monthly tax deduction (PCB)'), l.pcb),
    if (l.zakat > 0) (t('Zakat', 'Zakat'), l.zakat),
    if (l.otherDeduction > 0)
      ('${t('Potongan lain', 'Other deduction')}${l.adjustNote.isNotEmpty ? ' (${l.adjustNote})' : ''}', l.otherDeduction),
  ];
  final rows = math.max(earnings.length, deductions.length);

  pw.Widget money(String title, String second, List<(String, double)> items, String totalLabel, double total) {
    pw.Widget row(String k, String v, {bool strong = false, bool shade = false}) => pw.Container(
          color: shade ? _grey : null,
          height: 20,
          alignment: pw.Alignment.centerLeft,
          padding: const pw.EdgeInsets.symmetric(horizontal: 8),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(k, style: strong ? bold : value, maxLines: 1)),
            pw.Text(v, style: strong ? bold : value),
          ]),
        );
    return pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        headBar(title, second, right: 'RM'),
        for (final (k, v) in items) row(k, v < 0 ? '(${_n(-v)})' : _n(v)),
        for (var i = items.length; i < rows; i++) row(' ', ''),
        pw.Container(height: .8, color: _line),
        row(totalLabel, _n(total), strong: true, shade: true),
      ]),
    );
  }

  final takeHome = l.gross - l.deductions;
  final icTail = l.ic.replaceAll(RegExp(r'\D'), '');
  final qr = [
    t('SLIP GAJI', 'PAYSLIP'),
    c.name,
    l.name,
    if (icTail.length >= 4) 'KP ****${icTail.substring(icTail.length - 4)}',
    _monthLabel(d.month, en),
    '${t('Kasar', 'Gross')}: ${_rm(l.gross)}',
    '${t('Bersih', 'Net')}: ${_rm(takeHome)}',
    '${t('Kod', 'Code')}: ${d.verification}',
    if (c.phone.isNotEmpty) '${t('Sahkan', 'Verify')}: ${c.phone}',
  ].join('\n');
  final signed = c.stampOnPayslip && (kit.stamp != null || kit.signature != null || c.signatoryName.isNotEmpty);

  return pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
    build: (_) => pw.Stack(children: [
      if (d.draft)
        pw.Positioned.fill(
          child: pw.Center(
            child: pw.Transform.rotate(
              angle: .6,
              child: pw.Text(t('DRAF', 'DRAFT'),
                  style: pw.TextStyle(fontSize: 120, color: const PdfColor.fromInt(0x14000000), fontWeight: pw.FontWeight.bold)),
            ),
          ),
        ),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        // Employer
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (kit.logo != null) ...[
            pw.Image(pw.MemoryImage(kit.logo!), width: 48, height: 48),
            pw.SizedBox(width: 12),
          ],
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(c.name.toUpperCase(), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
              if (c.regNo.isNotEmpty) pw.Text('${t('No. Pendaftaran SSM', 'Company No.')}: ${c.regNo}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
              if (c.address.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 2),
                  child: pw.Text(c.address, style: const pw.TextStyle(fontSize: 8, color: _muted)),
                ),
              if (c.phone.isNotEmpty || c.email.isNotEmpty)
                pw.Text([if (c.phone.isNotEmpty) 'Tel: ${c.phone}', if (c.email.isNotEmpty) c.email].join('   '),
                    style: const pw.TextStyle(fontSize: 8, color: _muted)),
            ]),
          ),
          pw.SizedBox(width: 12),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text(t('SLIP GAJI', 'PAYSLIP'), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: 1)),
            pw.Text(t('PAYSLIP', 'SLIP GAJI'), style: const pw.TextStyle(fontSize: 7.5, color: _muted, letterSpacing: 2)),
            pw.SizedBox(height: 6),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                for (final (k, v) in [
                  (t('Bulan gaji', 'Pay period'), _monthLabel(d.month, en)),
                  (t('Tarikh bayaran', 'Payment date'), _dmy(d.payDate)),
                  (t('No. rujukan', 'Reference'), d.reference),
                ])
                  pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                    pw.SizedBox(width: 66, child: pw.Text(k, style: label)),
                    pw.Text(v, style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                  ]),
              ]),
            ),
          ]),
        ]),
        pw.SizedBox(height: 10),
        pw.Row(children: [
          pw.Container(width: 40, height: 3, color: _yellow),
          pw.Expanded(child: pw.Container(height: 1, color: _ink)),
        ]),
        if (c.epfNo.isNotEmpty || c.socsoNo.isNotEmpty || c.taxNo.isNotEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 4),
            child: pw.Text(
              [
                if (c.epfNo.isNotEmpty) '${t('No. Majikan KWSP', 'EPF Employer No.')}: ${c.epfNo}',
                if (c.socsoNo.isNotEmpty) '${t('No. Majikan PERKESO', 'SOCSO Employer No.')}: ${c.socsoNo}',
                if (c.taxNo.isNotEmpty) '${t('No. Majikan LHDN (E)', 'LHDN Employer No. (E)')}: ${c.taxNo}',
              ].join('     '),
              style: const pw.TextStyle(fontSize: 7.5, color: _muted),
            ),
          ),
        pw.SizedBox(height: 12),

        // Employee
        box(
          t('MAKLUMAT PEKERJA', 'EMPLOYEE DETAILS'),
          '',
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              child: pw.Column(children: [
                kv(t('Nama', 'Name'), l.name),
                kv(t('No. Kad Pengenalan', 'NRIC No.'), l.ic),
                kv(t('No. pekerja', 'Employee No.'), l.staffNo),
                kv(t('Jawatan', 'Position'), l.position),
                kv(t('Jabatan', 'Department'), l.dept),
                if (l.branch.isNotEmpty) kv(t('Cawangan', 'Branch'), l.branch),
                kv(t('Tarikh mula kerja', 'Date joined'), l.joinDate.isEmpty ? '' : _dateLabel(l.joinDate, en)),
              ]),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              child: pw.Column(children: [
                kv(t('No. KWSP', 'EPF No.'), l.epfNo),
                kv(t('No. PERKESO', 'SOCSO No.'), l.socsoNo),
                kv(t('No. cukai pendapatan', 'Income Tax No.'), l.taxNo),
                kv('Bank', l.bank),
                kv(t('No. akaun', 'Account No.'), l.bankAcc),
                kv(t('Kaedah bayaran', 'Payment method'), t('Pindahan bank', 'Bank transfer')),
              ]),
            ),
          ]),
        ),
        pw.SizedBox(height: 12),

        // Earnings and deductions
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
              child: money(t('PENDAPATAN', 'EARNINGS'), '', earnings, t('Jumlah pendapatan kasar', 'Gross earnings'), l.gross)),
          pw.SizedBox(width: 10),
          pw.Expanded(
              child: money(t('POTONGAN', 'DEDUCTIONS'), '', deductions, t('Jumlah potongan', 'Total deductions'), l.deductions)),
        ]),
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Text(
            '${t('Kadar gaji biasa (ORP, Akta Kerja 1955)', 'Ordinary rate of pay (Employment Act 1955)')}: '
            '${_rm(l.orpDaily)} ${t('sehari', 'per day')}, ${_rm(l.orpHourly)} ${t('sejam', 'per hour')}',
            style: sub,
          ),
        ),
        pw.SizedBox(height: 10),

        // Net pay
        pw.Container(
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _ink, width: 1.2)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Container(
              color: _yellow,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: pw.Row(children: [
                pw.Text(t('GAJI BERSIH', 'NET PAY'), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
                pw.Spacer(),
                pw.Text(_rm(takeHome), style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _ink)),
              ]),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 7),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                pw.Text(en ? ringgitInEnglish(takeHome) : ringgitInWords(takeHome),
                    style: pw.TextStyle(fontSize: 8.5, fontStyle: pw.FontStyle.italic)),
                if (l.claims > 0) ...[
                  pw.SizedBox(height: 6),
                  pw.Row(children: [
                    pw.Expanded(
                        child: pw.Text(
                            t('Bayaran balik tuntutan (bukan pendapatan, tidak dikenakan cukai)',
                                'Expense reimbursement (not income, not taxable)'),
                            style: value)),
                    pw.Text(_n(l.claims), style: value),
                  ]),
                  pw.SizedBox(height: 3),
                  pw.Row(children: [
                    pw.Expanded(child: pw.Text(t('Jumlah dikreditkan ke akaun bank', 'Total credited to bank account'), style: bold)),
                    pw.Text(_rm(l.net), style: bold),
                  ]),
                ],
              ]),
            ),
          ]),
        ),
        pw.SizedBox(height: 12),

        // Employer contributions, year to date, leave
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
            flex: 10,
            child: box(
              t('CARUMAN MAJIKAN', 'EMPLOYER'),
              '',
              pw.Column(children: [
                _line2(t('KWSP', 'EPF'), _n(l.epfEr)),
                _line2(t('PERKESO', 'SOCSO'), _n(l.socsoEr)),
                _line2(t('SIP', 'EIS'), _n(l.eisEr)),
                pw.Divider(color: _line, height: 6),
                _line2(t('Jumlah', 'Total'), _n(l.epfEr + l.socsoEr + l.eisEr), strong: true),
                pw.SizedBox(height: 3),
                pw.Text(t('Dibayar oleh majikan, tidak dipotong daripada gaji.', 'Paid by the employer, not deducted from pay.'),
                    style: const pw.TextStyle(fontSize: 6.5, color: _muted)),
              ]),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Expanded(
            flex: 11,
            child: box(
              '${t('TERKUMPUL', 'YEAR TO DATE')} ${d.month.substring(0, 4)}',
              '',
              pw.Column(children: [
                _line2(t('Pendapatan kasar', 'Gross earnings'), _n(d.ytd.gross)),
                _line2(t('KWSP pekerja', 'EPF (employee)'), _n(d.ytd.epf)),
                _line2(t('PERKESO pekerja', 'SOCSO (employee)'), _n(d.ytd.socso)),
                _line2(t('SIP pekerja', 'EIS (employee)'), _n(d.ytd.eis)),
                _line2('PCB', _n(d.ytd.pcb)),
                if (d.ytd.zakat > 0) _line2('Zakat', _n(d.ytd.zakat)),
              ]),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Expanded(
            flex: 10,
            child: box(
              t('CUTI ${d.month.substring(0, 4)}', 'LEAVE ${d.month.substring(0, 4)}'),
              '',
              pw.Column(children: [
                pw.Row(children: [
                  pw.Expanded(child: pw.SizedBox()),
                  pw.SizedBox(width: 30, child: pw.Text(t('Layak', 'Entitled'), style: label, textAlign: pw.TextAlign.right)),
                  pw.SizedBox(width: 30, child: pw.Text(t('Guna', 'Taken'), style: label, textAlign: pw.TextAlign.right)),
                  pw.SizedBox(width: 30, child: pw.Text(t('Baki', 'Balance'), style: label, textAlign: pw.TextAlign.right)),
                ]),
                pw.SizedBox(height: 3),
                for (final (k, ent, used) in [
                  (t('Tahunan', 'Annual'), l.annualEnt, l.annualUsed),
                  (t('Sakit', 'Sick'), l.sickEnt, l.sickUsed),
                ])
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(bottom: 3),
                    child: pw.Row(children: [
                      pw.Expanded(child: pw.Text(k, style: const pw.TextStyle(fontSize: 8.5))),
                      pw.SizedBox(width: 30, child: pw.Text(_num(ent), style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
                      pw.SizedBox(width: 30, child: pw.Text(_num(used), style: const pw.TextStyle(fontSize: 8.5), textAlign: pw.TextAlign.right)),
                      pw.SizedBox(
                          width: 30,
                          child: pw.Text(_num(ent - used),
                              style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold), textAlign: pw.TextAlign.right)),
                    ]),
                  ),
                pw.Divider(color: _line, height: 6),
                _line2(t('Cuti tanpa gaji bulan ini', 'Unpaid leave this month'), '${_num(l.unpaidDays)} ${t('hari', 'd')}'),
                _line2(t('Lebih masa bulan ini', 'Overtime this month'), '${_num(l.otHours)} ${t('jam', 'h')}'),
              ]),
            ),
          ),
        ]),
        pw.Spacer(),

        if (signed)
          pw.Align(
            alignment: pw.Alignment.centerRight,
            child: _signatureBlock(kit, c, t('Disahkan oleh', 'Verified by')),
          ),
        pw.SizedBox(height: 8),

        // Footer
        pw.Container(height: .8, color: _line),
        pw.SizedBox(height: 6),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: qr, width: 54, height: 54, drawText: false),
          pw.SizedBox(width: 10),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(
                  signed
                      ? t('Slip gaji ini dijana oleh komputer dan disahkan oleh majikan.', 'This payslip is computer-generated and verified by the employer.')
                      : t('Slip gaji ini dijana oleh komputer dan tidak memerlukan tandatangan.',
                          'This is a computer-generated payslip. No signature is required.'),
                  style: const pw.TextStyle(fontSize: 7.5, color: _ink)),
              pw.Text(
                  t('Imbas kod QR untuk ringkasan slip. Untuk pengesahan, hubungi majikan dan nyatakan kod pengesahan.',
                      'Scan the QR code for a summary. To verify, contact the employer and quote the verification code.'),
                  style: sub),
              if (c.phone.isNotEmpty || c.email.isNotEmpty)
                pw.Text('${c.name}${c.phone.isNotEmpty ? ', ${c.phone}' : ''}${c.email.isNotEmpty ? ', ${c.email}' : ''}', style: sub),
            ]),
          ),
          pw.SizedBox(width: 10),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('${t('Kod pengesahan', 'Verification code')}: ${d.verification}',
                style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
            pw.Text('${t('Dijana', 'Generated')}: ${_dmy(d.generatedAt)} ${two(d.generatedAt.hour)}:${two(d.generatedAt.minute)}', style: sub),
            pw.Text(t('SULIT', 'CONFIDENTIAL'),
                style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: _muted, letterSpacing: 1)),
          ]),
        ]),
      ]),
    ]),
  );
}

/// Stamp and signature over the signatory's name, for payslips and letters.
pw.Widget _signatureBlock(PdfKit kit, CompanySettings c, String caption) => pw.SizedBox(
      width: 190,
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(caption, style: const pw.TextStyle(fontSize: 8, color: _muted)),
        pw.SizedBox(
          height: 58,
          child: pw.Stack(children: [
            if (kit.stamp != null)
              pw.Positioned(left: 70, top: 0, child: pw.Opacity(opacity: .85, child: pw.Image(pw.MemoryImage(kit.stamp!), height: 58))),
            if (kit.signature != null) pw.Positioned(left: 0, top: 8, child: pw.Image(pw.MemoryImage(kit.signature!), height: 44)),
          ]),
        ),
        pw.Container(height: .8, color: _ink, width: 170),
        pw.SizedBox(height: 3),
        if (c.signatoryName.isNotEmpty) pw.Text(c.signatoryName, style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
        if (c.signatoryTitle.isNotEmpty) pw.Text(c.signatoryTitle, style: const pw.TextStyle(fontSize: 8)),
        pw.Text(c.name, style: const pw.TextStyle(fontSize: 8, color: _muted)),
      ]),
    );

pw.Widget _line2(String k, String v, {bool strong = false}) {
  final st = pw.TextStyle(fontSize: 8.5, fontWeight: strong ? pw.FontWeight.bold : null);
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Row(children: [pw.Expanded(child: pw.Text(k, style: st)), pw.Text(v, style: st)]),
  );
}

/// Month payroll: totals for statutory payments and the bank transfer list.
Future<Uint8List> payrollPdf(String company, String month, List<PayLine> lines, {required bool finalised, PdfKit? kit}) {
  double sum(double Function(PayLine) f) => lines.fold(0.0, (s, l) => s + f(l));
  final doc = _doc(kit ?? PdfKit.basic(), title: 'Gaji ${monthLabel(month)}', author: company);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    header: (_) => _header(company, finalised ? 'Ringkasan gaji (dimuktamadkan)' : 'Ringkasan gaji (DRAF)', monthLabel(month)),
    build: (_) => [
      pw.Text('Bayaran bank', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      pw.TableHelper.fromTextArray(
        headers: ['Nama', 'No. KP', 'Bank', 'No. akaun', 'Gaji bersih'],
        data: [for (final l in lines) [l.name, l.ic, l.bank, l.bankAcc, _rm(l.net)]],
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
        cellStyle: const pw.TextStyle(fontSize: 9),
        headerDecoration: const pw.BoxDecoration(color: _yellow),
        cellAlignments: {4: pw.Alignment.centerRight},
        border: pw.TableBorder.all(color: _line),
      ),
      pw.SizedBox(height: 4),
      _row('Jumlah dipindahkan', _rm(sum((l) => l.net)), bold: true),
      pw.SizedBox(height: 18),
      pw.Text('Caruman berkanun untuk dibayar', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 6),
      pw.TableHelper.fromTextArray(
        headers: ['Nama', 'Kasar', 'KWSP pekerja', 'KWSP majikan', 'PERKESO', 'SKBBK', 'SIP', 'PCB', 'Zakat'],
        data: [
          for (final l in lines)
            [l.name, _n(l.gross), _n(l.epfEe), _n(l.epfEr), _n(l.socsoEe + l.socsoEr), _n(l.skbbkEe), _n(l.eisEe + l.eisEr), _n(l.pcb), _n(l.zakat)],
          ['JUMLAH', _n(sum((l) => l.gross)), _n(sum((l) => l.epfEe)), _n(sum((l) => l.epfEr)),
            _n(sum((l) => l.socsoEe + l.socsoEr)), _n(sum((l) => l.skbbkEe)), _n(sum((l) => l.eisEe + l.eisEr)), _n(sum((l) => l.pcb)), _n(sum((l) => l.zakat))],
        ],
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 8),
        cellStyle: const pw.TextStyle(fontSize: 8),
        headerDecoration: const pw.BoxDecoration(color: _yellow),
        cellAlignments: {for (var i = 1; i < 9; i++) i: pw.Alignment.centerRight},
        border: pw.TableBorder.all(color: _line),
      ),
      pw.SizedBox(height: 10),
      _row('KWSP (pekerja + majikan)', _rm(sum((l) => l.epfEe + l.epfEr))),
      _row('PERKESO (pekerja + majikan + SKBBK)', _rm(sum((l) => l.socsoEe + l.socsoEr + l.skbbkEe))),
      _row('SIP (pekerja + majikan)', _rm(sum((l) => l.eisEe + l.eisEr))),
      _row('PCB / MTD ke LHDN', _rm(sum((l) => l.pcb))),
      if (sum((l) => l.zakat) > 0) _row('Zakat ke pusat zakat', _rm(sum((l) => l.zakat))),
      _row('Jumlah kos majikan', _rm(sum((l) => l.employerCost)), bold: true),
      pw.SizedBox(height: 16),
      pw.Text('Caruman dikira ikut Jadual Ketiga KWSP (1 Okt 2025), jadual caruman PERKESO Akta 4 & Akta 800 (termasuk SKBBK dari Jun 2026) dan Spesifikasi PCB LHDN 2026.',
          style: const pw.TextStyle(fontSize: 8, color: _muted)),
    ],
  ));
  return doc.save();
}

/// Year totals per employee from finalised payroll, to help fill Borang EA.
Future<Uint8List> yearPdf(
    String company, int year, List<({String name, String ic, double gross, double epf, double socso, double eis, double pcb, int months})> rows,
    {PdfKit? kit}) {
  final doc = _doc(kit ?? PdfKit.basic(), title: 'Ringkasan saraan $year', author: company);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4.landscape,
    margin: const pw.EdgeInsets.all(32),
    header: (_) => _header(company, 'Ringkasan saraan tahunan (untuk Borang EA)', '$year'),
    build: (_) => [
      pw.TableHelper.fromTextArray(
        headers: ['Nama', 'No. KP', 'Bulan', 'Saraan kasar', 'KWSP', 'PERKESO', 'SIP', 'PCB'],
        data: [
          for (final r in rows)
            [r.name, r.ic, '${r.months}', _rm(r.gross), _rm(r.epf), _rm(r.socso), _rm(r.eis), _rm(r.pcb)],
        ],
        headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
        cellStyle: const pw.TextStyle(fontSize: 9),
        headerDecoration: const pw.BoxDecoration(color: _yellow),
        cellAlignments: {for (var i = 2; i < 8; i++) i: pw.Alignment.centerRight},
        border: pw.TableBorder.all(color: _line),
      ),
      pw.SizedBox(height: 10),
      pw.Text('Hanya bulan yang sudah dimuktamadkan dikira. Borang EA mesti diberi kepada pekerja sebelum 28 Februari.',
          style: const pw.TextStyle(fontSize: 8, color: _muted)),
    ],
  ));
  return doc.save();
}

/// Download on the web, share sheet on phones.
Future<void> sharePdf(Uint8List bytes, String filename) => Printing.sharePdf(bytes: bytes, filename: filename);
