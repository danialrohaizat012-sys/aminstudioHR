import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../format.dart';
import '../models.dart';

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

/// Everything printed on one payslip.
class PayslipDoc {
  PayslipDoc({
    required this.company,
    required this.month,
    required this.line,
    required this.ytd,
    required this.payDate,
    required this.generatedAt,
    this.logo,
    this.draft = false,
  });

  final CompanySettings company;
  final String month; // yyyy-mm
  final PayLine line;
  final ({double gross, double epf, double socso, double eis, double pcb, double zakat}) ytd;
  final DateTime payDate;
  final DateTime generatedAt;
  final Uint8List? logo; // PNG
  final bool draft;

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

/// The payslip, A4 portrait. Written to the standard banks and financing
/// officers look for: employer identity and registration numbers, the
/// employee's statutory numbers, itemised earnings and deductions, net pay in
/// figures and words, employer contributions and year-to-date totals.
Future<Uint8List> payslipPdf(PayslipDoc d) {
  final l = d.line;
  final c = d.company;
  final doc = pw.Document(title: 'Slip gaji ${l.name} ${monthLabel(d.month)}', author: c.name, creator: 'Amin Studio HR');
  const label = pw.TextStyle(fontSize: 7.5, color: _muted);
  const value = pw.TextStyle(fontSize: 9);
  final bold = pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold);
  final head = pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: .4);

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 5),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: 92, child: pw.Text(k, style: label)),
          pw.Expanded(child: pw.Text(v.isEmpty ? '-' : v, style: value)),
        ]),
      );

  pw.Widget box(String title, String sub, pw.Widget child) => pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
        child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
          pw.Container(
            color: _grey,
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            child: pw.Row(children: [
              pw.Text(title, style: head),
              pw.SizedBox(width: 4),
              pw.Text(sub, style: const pw.TextStyle(fontSize: 7, color: _muted)),
            ]),
          ),
          pw.Padding(padding: const pw.EdgeInsets.fromLTRB(8, 7, 8, 4), child: child),
        ]),
      );

  // Earnings and deductions, padded to the same height so totals line up.
  final earnings = <(String, double)>[
    ('Gaji pokok', l.basic),
    if (l.allowance > 0) ('Elaun tetap', l.allowance),
    if (l.overtime > 0) ('Kerja lebih masa (${_hours(l.otHours)})', l.overtime),
    if (l.commission > 0) ('Komisen', l.commission),
    if (l.jobCommission > 0) ('Komisen job (${l.jobCount} job)', l.jobCommission),
    if (l.bonus > 0) ('Bonus', l.bonus),
    if (l.extraAllowance > 0) ('Elaun tambahan', l.extraAllowance),
    if (l.unpaidLeave > 0) ('Potongan cuti tanpa gaji (${_days(l.unpaidDays)})', -l.unpaidLeave),
  ];
  final deductions = <(String, double)>[
    ('KWSP (bahagian pekerja)', l.epfEe),
    ('PERKESO (bahagian pekerja)', l.socsoEe),
    if (l.skbbkEe > 0) ('PERKESO LINDUNG 24 Jam (SKBBK)', l.skbbkEe),
    ('SIP (bahagian pekerja)', l.eisEe),
    ('PCB / Potongan cukai bulanan', l.pcb),
    if (l.zakat > 0) ('Zakat', l.zakat),
    if (l.otherDeduction > 0) ('Potongan lain${l.adjustNote.isNotEmpty ? ' (${l.adjustNote})' : ''}', l.otherDeduction),
  ];
  final rows = math.max(earnings.length, deductions.length);

  pw.Widget money(String title, String sub, List<(String, double)> items, String totalLabel, double total) {
    pw.Widget row(String k, String v, {bool strong = false, bool shade = false}) => pw.Container(
          color: shade ? _grey : null,
          height: 20,
          alignment: pw.Alignment.centerLeft,
          padding: const pw.EdgeInsets.symmetric(horizontal: 8),
          child: pw.Row(children: [
            pw.Expanded(child: pw.Text(k, style: strong ? bold : value)),
            pw.Text(v, style: strong ? bold : value),
          ]),
        );
    return pw.Container(
      decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
      child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        pw.Container(
          color: _grey,
          padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: pw.Row(children: [
            pw.Text(title, style: head),
            pw.SizedBox(width: 4),
            pw.Text(sub, style: const pw.TextStyle(fontSize: 7, color: _muted)),
            pw.Spacer(),
            pw.Text('RM', style: head),
          ]),
        ),
        for (final (k, v) in items) row(k, v < 0 ? '(${_n(-v)})' : _n(v)),
        for (var i = items.length; i < rows; i++) row(' ', ''),
        pw.Container(height: .8, color: _line),
        row(totalLabel, _n(total), strong: true, shade: true),
      ]),
    );
  }

  final takeHome = l.gross - l.deductions;
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 32, 36, 28),
    build: (_) => pw.Stack(children: [
      if (d.draft)
        pw.Positioned.fill(
          child: pw.Center(
            child: pw.Transform.rotate(
              angle: .6,
              child: pw.Text('DRAF', style: pw.TextStyle(fontSize: 120, color: PdfColor.fromInt(0x14000000), fontWeight: pw.FontWeight.bold)),
            ),
          ),
        ),
      pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        // Employer
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          if (d.logo != null) ...[
            pw.Image(pw.MemoryImage(d.logo!), width: 48, height: 48),
            pw.SizedBox(width: 12),
          ],
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(c.name.toUpperCase(), style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: _ink)),
              if (c.regNo.isNotEmpty) pw.Text('No. Pendaftaran SSM: ${c.regNo}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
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
            pw.Text('SLIP GAJI', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _ink, letterSpacing: 1)),
            pw.Text('PAYSLIP', style: const pw.TextStyle(fontSize: 7.5, color: _muted, letterSpacing: 2)),
            pw.SizedBox(height: 6),
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 5),
              decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                for (final (k, v) in [
                  ('Bulan gaji', monthLabel(d.month)),
                  ('Tarikh bayaran', _dmy(d.payDate)),
                  ('No. rujukan', d.reference),
                ])
                  pw.Row(mainAxisSize: pw.MainAxisSize.min, children: [
                    pw.SizedBox(width: 62, child: pw.Text(k, style: label)),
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
                if (c.epfNo.isNotEmpty) 'No. Majikan KWSP: ${c.epfNo}',
                if (c.socsoNo.isNotEmpty) 'No. Majikan PERKESO: ${c.socsoNo}',
                if (c.taxNo.isNotEmpty) 'No. Majikan LHDN (E): ${c.taxNo}',
              ].join('     '),
              style: const pw.TextStyle(fontSize: 7.5, color: _muted),
            ),
          ),
        pw.SizedBox(height: 12),

        // Employee
        box(
          'MAKLUMAT PEKERJA',
          '/ Employee details',
          pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(
              child: pw.Column(children: [
                kv('Nama', l.name),
                kv('No. Kad Pengenalan', l.ic),
                kv('No. pekerja', l.staffNo),
                kv('Jawatan', l.position),
                kv('Jabatan', l.dept),
                kv('Tarikh mula kerja', l.joinDate.isEmpty ? '' : fmtDate(l.joinDate)),
              ]),
            ),
            pw.SizedBox(width: 16),
            pw.Expanded(
              child: pw.Column(children: [
                kv('No. KWSP', l.epfNo),
                kv('No. PERKESO', l.socsoNo),
                kv('No. cukai pendapatan', l.taxNo),
                kv('Bank', l.bank),
                kv('No. akaun', l.bankAcc),
                kv('Kaedah bayaran', 'Pindahan bank'),
              ]),
            ),
          ]),
        ),
        pw.SizedBox(height: 12),

        // Earnings and deductions
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: money('PENDAPATAN', '/ Earnings', earnings, 'Jumlah pendapatan kasar', l.gross)),
          pw.SizedBox(width: 10),
          pw.Expanded(child: money('POTONGAN', '/ Deductions', deductions, 'Jumlah potongan', l.deductions)),
        ]),
        pw.SizedBox(height: 12),

        // Net pay
        pw.Container(
          decoration: pw.BoxDecoration(border: pw.Border.all(color: _ink, width: 1.2)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            pw.Container(
              color: _yellow,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: pw.Row(children: [
                pw.Text('GAJI BERSIH', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: _ink)),
                pw.SizedBox(width: 4),
                pw.Text('/ Net pay', style: const pw.TextStyle(fontSize: 8, color: _ink)),
                pw.Spacer(),
                pw.Text(_rm(takeHome), style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _ink)),
              ]),
            ),
            pw.Padding(
              padding: const pw.EdgeInsets.fromLTRB(10, 6, 10, 7),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
                pw.Text(ringgitInWords(takeHome), style: pw.TextStyle(fontSize: 8.5, fontStyle: pw.FontStyle.italic)),
                if (l.claims > 0) ...[
                  pw.SizedBox(height: 6),
                  pw.Row(children: [
                    pw.Expanded(child: pw.Text('Bayaran balik tuntutan (bukan pendapatan, tidak dikenakan cukai)', style: value)),
                    pw.Text(_n(l.claims), style: value),
                  ]),
                  pw.SizedBox(height: 3),
                  pw.Row(children: [
                    pw.Expanded(child: pw.Text('Jumlah dikreditkan ke akaun bank', style: bold)),
                    pw.Text(_rm(l.net), style: bold),
                  ]),
                ],
              ]),
            ),
          ]),
        ),
        pw.SizedBox(height: 12),

        // Employer contributions, year to date, attendance
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
            flex: 10,
            child: box(
              'CARUMAN MAJIKAN',
              '/ Employer',
              pw.Column(children: [
                _line2('KWSP', _n(l.epfEr)),
                _line2('PERKESO', _n(l.socsoEr)),
                _line2('SIP', _n(l.eisEr)),
                pw.Divider(color: _line, height: 6),
                _line2('Jumlah', _n(l.epfEr + l.socsoEr + l.eisEr), strong: true),
                pw.SizedBox(height: 3),
                pw.Text('Dibayar oleh majikan, tidak dipotong daripada gaji.', style: const pw.TextStyle(fontSize: 6.5, color: _muted)),
              ]),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Expanded(
            flex: 12,
            child: box(
              'TERKUMPUL ${d.month.substring(0, 4)}',
              '/ Year to date',
              pw.Column(children: [
                _line2('Pendapatan kasar', _n(d.ytd.gross)),
                _line2('KWSP pekerja', _n(d.ytd.epf)),
                _line2('PERKESO pekerja', _n(d.ytd.socso)),
                _line2('SIP pekerja', _n(d.ytd.eis)),
                _line2('PCB', _n(d.ytd.pcb)),
                if (d.ytd.zakat > 0) _line2('Zakat', _n(d.ytd.zakat)),
              ]),
            ),
          ),
          pw.SizedBox(width: 10),
          pw.Expanded(
            flex: 9,
            child: box(
              'KEHADIRAN',
              '/ Attendance',
              pw.Column(children: [
                _line2('Cuti tanpa gaji', _days(l.unpaidDays)),
                _line2('Lebih masa', _hours(l.otHours)),
                if (l.jobCount > 0) _line2('Job', '${l.jobCount}'),
              ]),
            ),
          ),
        ]),
        pw.Spacer(),

        // Footer
        pw.Container(height: .8, color: _line),
        pw.SizedBox(height: 6),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text('Slip gaji ini dijana oleh komputer dan tidak memerlukan tandatangan.',
                  style: const pw.TextStyle(fontSize: 7.5, color: _ink)),
              pw.Text('This is a computer-generated payslip. No signature is required.',
                  style: const pw.TextStyle(fontSize: 7, color: _muted)),
              if (c.phone.isNotEmpty || c.email.isNotEmpty)
                pw.Text(
                    'Pengesahan: hubungi ${c.name}${c.phone.isNotEmpty ? ', ${c.phone}' : ''}${c.email.isNotEmpty ? ', ${c.email}' : ''} dan nyatakan kod pengesahan.',
                    style: const pw.TextStyle(fontSize: 7, color: _muted)),
            ]),
          ),
          pw.SizedBox(width: 10),
          pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('Kod pengesahan: ${d.verification}', style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
            pw.Text('Dijana: ${_dmy(d.generatedAt)} ${two(d.generatedAt.hour)}:${two(d.generatedAt.minute)}',
                style: const pw.TextStyle(fontSize: 7, color: _muted)),
            pw.Text('SULIT', style: pw.TextStyle(fontSize: 7, fontWeight: pw.FontWeight.bold, color: _muted, letterSpacing: 1)),
          ]),
        ]),
      ]),
    ]),
  ));
  return doc.save();
}

pw.Widget _line2(String k, String v, {bool strong = false}) {
  final st = pw.TextStyle(fontSize: 8.5, fontWeight: strong ? pw.FontWeight.bold : null);
  return pw.Padding(
    padding: const pw.EdgeInsets.only(bottom: 3),
    child: pw.Row(children: [pw.Expanded(child: pw.Text(k, style: st)), pw.Text(v, style: st)]),
  );
}

String _days(double d) => '${d % 1 == 0 ? d.toInt() : d} hari';
String _hours(double h) => '${h % 1 == 0 ? h.toInt() : h.toStringAsFixed(1)} jam';

/// Month payroll: totals for statutory payments and the bank transfer list.
Future<Uint8List> payrollPdf(String company, String month, List<PayLine> lines, {required bool finalised}) {
  double sum(double Function(PayLine) f) => lines.fold(0.0, (s, l) => s + f(l));
  final doc = pw.Document(title: 'Gaji ${monthLabel(month)}', author: company);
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
    String company, int year, List<({String name, String ic, double gross, double epf, double socso, double eis, double pcb, int months})> rows) {
  final doc = pw.Document(title: 'Ringkasan saraan $year', author: company);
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
