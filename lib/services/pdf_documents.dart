// Letters and statutory forms that employees take to banks: the employer's
// confirmation of employment and income, and Borang EA.

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../format.dart';
import '../models.dart';
import 'pdf_reports.dart';

const _ink = PdfColor.fromInt(0xFF141414);
const _muted = PdfColor.fromInt(0xFF5F5F5F);
const _line = PdfColor.fromInt(0xFFDDDDDD);
const _yellow = PdfColor.fromInt(0xFFFFCE00);
const _grey = PdfColor.fromInt(0xFFF3F3F1);

String _rm(double v) => rm(v).replaceAll('−', '-');
String _n(double v) => _rm(v).replaceFirst('RM ', '');
String _dmy(DateTime d) => '${two(d.day)}/${two(d.month)}/${d.year}';
String _code(String raw) {
  final h = sha256.convert(utf8.encode(raw)).toString().toUpperCase();
  return '${h.substring(0, 4)}-${h.substring(4, 8)}-${h.substring(8, 12)}';
}

const _monthsEn = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October',
  'November', 'December'];
String _longDate(DateTime d, bool en) =>
    en ? '${d.day} ${_monthsEn[d.month - 1]} ${d.year}' : '${d.day} ${monthsMs[d.month - 1]} ${d.year}';

pw.Widget _letterhead(PdfKit kit, CompanySettings c) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
        if (kit.logo != null) ...[pw.Image(pw.MemoryImage(kit.logo!), width: 52, height: 52), pw.SizedBox(width: 12)],
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text(c.name.toUpperCase(), style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: _ink)),
              if (c.regNo.isNotEmpty) ...[
                pw.SizedBox(width: 6),
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 2),
                  child: pw.Text('(${c.regNo})', style: const pw.TextStyle(fontSize: 8, color: _muted)),
                ),
              ],
            ]),
            if (c.address.isNotEmpty) pw.Text(c.address, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
            if (c.phone.isNotEmpty || c.email.isNotEmpty)
              pw.Text([if (c.phone.isNotEmpty) 'Tel: ${c.phone}', if (c.email.isNotEmpty) c.email].join('   |   '),
                  style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
          ]),
        ),
      ]),
      pw.SizedBox(height: 10),
      pw.Row(children: [
        pw.Container(width: 40, height: 3, color: _yellow),
        pw.Expanded(child: pw.Container(height: 1, color: _ink)),
      ]),
    ]);

pw.Widget _signature(PdfKit kit, CompanySettings c, String closing) => pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(closing, style: const pw.TextStyle(fontSize: 10)),
        pw.SizedBox(
          height: 66,
          width: 220,
          child: pw.Stack(children: [
            if (kit.stamp != null)
              pw.Positioned(left: 90, top: 0, child: pw.Opacity(opacity: .85, child: pw.Image(pw.MemoryImage(kit.stamp!), height: 66))),
            if (kit.signature != null) pw.Positioned(left: 0, top: 10, child: pw.Image(pw.MemoryImage(kit.signature!), height: 50)),
          ]),
        ),
        pw.Container(height: .8, width: 190, color: _ink),
        pw.SizedBox(height: 3),
        pw.Text(c.signatoryName.isEmpty ? '(                                  )' : c.signatoryName,
            style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        if (c.signatoryTitle.isNotEmpty) pw.Text(c.signatoryTitle, style: const pw.TextStyle(fontSize: 9.5)),
        pw.Text(c.name, style: const pw.TextStyle(fontSize: 9.5)),
      ],
    );

/// Employment status line for the letter.
String employmentStatus(Employee e, DateTime today, {bool english = false}) {
  final now = ymd(today);
  if (e.probationEnd != null && e.probationEnd!.compareTo(now) >= 0) {
    return english
        ? 'On probation until ${_longDate(parseYmd(e.probationEnd!), true)}'
        : 'Dalam tempoh percubaan sehingga ${_longDate(parseYmd(e.probationEnd!), false)}';
  }
  if (e.contractEnd != null) {
    return english
        ? 'Contract until ${_longDate(parseYmd(e.contractEnd!), true)}'
        : 'Kontrak sehingga ${_longDate(parseYmd(e.contractEnd!), false)}';
  }
  return english ? 'Permanent' : 'Tetap';
}

/// "Surat pengesahan jawatan dan pendapatan" for a loan, visa or tenancy.
Future<Uint8List> employmentLetterPdf(
  PdfKit kit, {
  required CompanySettings company,
  required Employee employee,
  required String purpose,
  required DateTime date,
  required double averageGross,
  required int averageMonths,
  bool english = false,
}) {
  final c = company, e = employee;
  String t(String ms, String en) => english ? en : ms;
  final ref = '${t('SP', 'EL')}/${date.year}/${e.staffNo.isNotEmpty ? e.staffNo : e.id.toUpperCase()}/${two(date.month)}${two(date.day)}';
  final code = _code([ref, e.ic, e.salary, e.allowance, averageGross, ymd(date)].join('|'));
  final years = date.difference(e.joinDate).inDays ~/ 365;
  final months = ((date.difference(e.joinDate).inDays % 365) / 30.4).floor();
  final service = english
      ? '${years > 0 ? '$years year${years == 1 ? '' : 's'} ' : ''}$months month${months == 1 ? '' : 's'}'
      : '${years > 0 ? '$years tahun ' : ''}$months bulan';
  const body = pw.TextStyle(fontSize: 10, lineSpacing: 2);

  final rows = <(String, String)>[
    (t('Nama', 'Name'), e.name),
    (t('No. Kad Pengenalan', 'NRIC No.'), e.ic),
    if (e.staffNo.isNotEmpty) (t('No. pekerja', 'Employee No.'), e.staffNo),
    (t('Jawatan', 'Position'), e.position),
    if (e.dept.isNotEmpty) (t('Jabatan', 'Department'), e.dept),
    (t('Tarikh mula berkhidmat', 'Date joined'), _longDate(e.joinDate, english)),
    (t('Tempoh perkhidmatan', 'Length of service'), service),
    (t('Status jawatan', 'Employment status'), employmentStatus(e, date, english: english)),
    (t('Gaji pokok sebulan', 'Basic salary per month'), _rm(e.salary)),
    if (e.allowance > 0) (t('Elaun tetap sebulan', 'Fixed allowance per month'), _rm(e.allowance)),
    if (averageMonths > 0)
      (t('Purata pendapatan kasar ($averageMonths bulan terakhir)', 'Average gross income (last $averageMonths months)'),
          _rm(averageGross)),
    if (e.bank.isNotEmpty) (t('Akaun gaji', 'Salary account'), '${e.bank} ${e.bankAcc}'),
  ];

  final doc = pw.Document(title: t('Surat pengesahan jawatan', 'Employment confirmation letter'), author: c.name, theme: kit.theme);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(56, 34, 56, 28),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      _letterhead(kit, c),
      pw.SizedBox(height: 14),
      pw.Row(children: [
        pw.Expanded(child: pw.Text('${t('Ruj. kami', 'Our ref.')}: $ref', style: body)),
        pw.Text('${t('Tarikh', 'Date')}: ${_longDate(date, english)}', style: body),
      ]),
      pw.SizedBox(height: 14),
      pw.Text(t('KEPADA SESIAPA YANG BERKENAAN', 'TO WHOM IT MAY CONCERN'), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
      pw.SizedBox(height: 12),
      pw.Text(t('Tuan / Puan,', 'Dear Sir / Madam,'), style: body),
      pw.SizedBox(height: 10),
      pw.Text(
        '${t('PENGESAHAN JAWATAN DAN PENDAPATAN', 'CONFIRMATION OF EMPLOYMENT AND INCOME')}: ${e.name.toUpperCase()}'
        '${e.ic.isNotEmpty ? ' (${t('NO. KP', 'NRIC')}: ${e.ic})' : ''}',
        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, decoration: pw.TextDecoration.underline),
      ),
      pw.SizedBox(height: 10),
      pw.Text(t('Dengan segala hormatnya perkara di atas adalah dirujuk.', 'We refer to the above matter.'), style: body),
      pw.SizedBox(height: 8),
      pw.Text(
          t('2.   Dengan ini kami mengesahkan bahawa penama di atas adalah pekerja ${c.name} dengan butiran seperti berikut:',
              '2.   We hereby confirm that the above-named is an employee of ${c.name} with the following details:'),
          style: body),
      pw.SizedBox(height: 8),
      pw.Container(
        decoration: pw.BoxDecoration(border: pw.Border.all(color: _line, width: .8)),
        child: pw.Column(children: [
          for (var i = 0; i < rows.length; i++)
            pw.Container(
              color: i.isEven ? _grey : null,
              padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 3.5),
              child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.SizedBox(width: 190, child: pw.Text(rows[i].$1, style: const pw.TextStyle(fontSize: 9.5, color: _muted))),
                pw.Expanded(child: pw.Text(rows[i].$2, style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold))),
              ]),
            ),
        ]),
      ),
      pw.SizedBox(height: 10),
      pw.Text(
          t('3.   Surat ini dikeluarkan atas permintaan penama untuk tujuan $purpose. Surat ini hanya mengesahkan maklumat di atas '
              'dan tidak menjadikan syarikat penjamin atau penanggung kepada sebarang obligasi penama.',
              '3.   This letter is issued at the request of the above-named for the purpose of $purpose. It only confirms the '
              'information above and does not make the company a guarantor of any obligation of the above-named.'),
          style: body),
      pw.SizedBox(height: 8),
      pw.Text(
          t('4.   Sebarang pertanyaan boleh dikemukakan kepada pihak kami${c.phone.isNotEmpty ? ' di talian ${c.phone}' : ''}'
              '${c.email.isNotEmpty ? ' atau emel ${c.email}' : ''} dengan menyatakan rujukan di atas.',
              '4.   For any enquiries, please contact us${c.phone.isNotEmpty ? ' at ${c.phone}' : ''}'
              '${c.email.isNotEmpty ? ' or ${c.email}' : ''}, quoting the reference above.'),
          style: body),
      pw.SizedBox(height: 12),
      pw.Text(t('Sekian, terima kasih.', 'Thank you.'), style: body),
      pw.SizedBox(height: 14),
      _signature(kit, c, t('Yang benar,', 'Yours faithfully,')),
      pw.Spacer(),
      pw.Container(height: .8, color: _line),
      pw.SizedBox(height: 5),
      pw.Row(children: [
        pw.Expanded(
          child: pw.Text(t('Surat ini dijana oleh sistem HR syarikat.', 'This letter is generated by the company HR system.'),
              style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
        ),
        pw.Text('${t('Kod pengesahan', 'Verification code')}: $code', style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold)),
      ]),
    ]),
  ));
  return doc.save();
}

/// Year figures for Borang EA.
class EaData {
  EaData({
    required this.year,
    required this.employee,
    required this.salary,
    required this.commissionBonus,
    required this.allowances,
    required this.pcb,
    required this.zakat,
    required this.epf,
    required this.socso,
    required this.skbbk,
    required this.eis,
    required this.openingIncluded,
  });

  final int year;
  final Employee employee;
  final double salary; // B1(a): salary, wages, leave pay, overtime
  final double commissionBonus; // B1(b): commission and bonus
  final double allowances; // B1(c): allowances
  final double pcb, zakat, epf, socso, skbbk, eis;
  final double openingIncluded; // pay from before the system, included in B1(a)

  double get total => salary + commissionBonus + allowances;
}

/// Borang EA (C.P.8A): statement of remuneration for the year, following the
/// sections and line numbers of LHDN's form.
Future<Uint8List> eaFormPdf(PdfKit kit, CompanySettings c, EaData d, {required DateTime date}) {
  final e = d.employee;
  final serial = 'EA/${d.year}/${e.staffNo.isNotEmpty ? e.staffNo : e.id.toUpperCase()}';
  final joinedThisYear = e.joinDate.year == d.year;
  const small = pw.TextStyle(fontSize: 7.5);
  const normal = pw.TextStyle(fontSize: 8);
  final bold = pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold);

  pw.Widget section(String letter, String title) => pw.Container(
        margin: const pw.EdgeInsets.only(top: 6),
        color: _grey,
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: pw.Text('$letter   $title', style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
      );
  pw.Widget line(String no, String text, {String? amount, bool strong = false}) => pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: .5))),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.SizedBox(width: 26, child: pw.Text(no, style: normal)),
          pw.Expanded(child: pw.Text(text, style: strong ? bold : normal)),
          pw.SizedBox(width: 90, child: pw.Text(amount ?? '', style: strong ? bold : normal, textAlign: pw.TextAlign.right)),
        ]),
      );
  pw.Widget field(String no, String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
        child: pw.Row(children: [
          pw.SizedBox(width: 18, child: pw.Text(no, style: normal)),
          pw.SizedBox(width: 250, child: pw.Text(k, style: normal)),
          pw.Expanded(child: pw.Text(v.isEmpty ? '-' : v, style: bold)),
        ]),
      );
  String m(double v) => v == 0 ? '-' : _n(v);

  final doc = pw.Document(title: 'Borang EA ${d.year} ${e.name}', author: c.name, theme: kit.theme);
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 24, 36, 20),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('(C.P.8A)', style: small),
            pw.Text('No. Siri: $serial', style: small),
            pw.Text('No. Majikan E: ${c.taxNo.isEmpty ? '-' : c.taxNo}', style: small),
          ]),
        ),
        pw.Column(children: [
          pw.Text('MALAYSIA', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          pw.Text('CUKAI PENDAPATAN', style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 3),
          pw.Text('PENYATA SARAAN DARIPADA PENGGAJIAN', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
          pw.Text('BAGI TAHUN BERAKHIR 31 DISEMBER ${d.year}', style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold)),
        ]),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('EA', style: pw.TextStyle(fontSize: 28, fontWeight: pw.FontWeight.bold)),
            pw.Text('No. Cukai Pendapatan Pekerja:', style: small),
            pw.Text(e.taxNo.isEmpty ? '-' : e.taxNo, style: bold),
          ]),
        ),
      ]),
      pw.SizedBox(height: 4),
      pw.Text('BORANG EA INI PERLU DISEDIAKAN UNTUK DISERAHKAN KEPADA PEKERJA BAGI TUJUAN CUKAI PENDAPATANNYA',
          style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold), textAlign: pw.TextAlign.center),
      section('A', 'BUTIRAN PEKERJA'),
      field('1.', 'Nama penuh pekerja', e.name),
      field('2.', 'Jawatan', e.position),
      field('3.', 'No. kakitangan / No. gaji', e.staffNo),
      field('4.', 'No. K.P. Baru', e.ic),
      field('5.', 'No. Pasport', ''),
      field('6.', 'No. KWSP', e.epfNo),
      field('7.', 'No. PERKESO', e.socsoNo.isNotEmpty ? e.socsoNo : e.ic),
      field('8.', 'Bilangan anak yang layak untuk pelepasan cukai', e.taxCategory == 1 ? '0' : '${e.children}'),
      field('9.', 'Jika bekerja tidak genap setahun: (a) Tarikh mula berkhidmat',
          joinedThisYear ? _dmy(e.joinDate) : '-'),
      field('', '(b) Tarikh tamat berkhidmat', e.active ? '-' : ''),
      section('B', 'PENDAPATAN PENGGAJIAN, MANFAAT DAN TEMPAT KEDIAMAN (RM)'),
      pw.Padding(
        padding: const pw.EdgeInsets.fromLTRB(6, 2, 6, 0),
        child: pw.Text('(Tidak termasuk elaun / perkuisit / pemberian / manfaat yang dikecualikan cukai)', style: small),
      ),
      line('1.(a)', 'Gaji kasar, upah atau gaji cuti (termasuk gaji lebih masa)', amount: m(d.salary)),
      line('(b)', 'Fi (termasuk fi pengarah), komisen atau bonus', amount: m(d.commissionBonus)),
      line('(c)', 'Tip kasar, perkuisit, penerimaan sagu hati atau elaun-elaun lain', amount: m(d.allowances)),
      line('(d)', 'Cukai pendapatan yang dibayar oleh majikan bagi pihak pekerja', amount: '-'),
      line('(e)', 'Manfaat Skim Opsyen Saham Pekerja (ESOS)', amount: '-'),
      line('(f)', 'Ganjaran', amount: '-'),
      line('2.', 'Butiran bayaran tunggakan dan lain-lain bagi tahun-tahun terdahulu dalam tahun semasa', amount: '-'),
      line('3.', 'Manfaat berupa barangan', amount: '-'),
      line('4.', 'Nilai tempat kediaman', amount: '-'),
      line('5.', 'Bayaran balik daripada Kumpulan Wang Simpanan / Pencen yang tidak diluluskan', amount: '-'),
      line('6.', 'Pampasan kerana kehilangan pekerjaan', amount: '-'),
      section('C', 'PENCEN DAN LAIN-LAIN (RM)'),
      line('1.', 'Pencen', amount: '-'),
      line('2.', 'Anuiti atau bayaran berkala yang lain', amount: '-'),
      line('', 'JUMLAH', amount: _n(d.total), strong: true),
      section('D', 'JUMLAH POTONGAN (RM)'),
      line('1.', 'Potongan Cukai Bulanan (PCB) yang dibayar kepada LHDNM', amount: m(d.pcb)),
      line('2.', 'Arahan Potongan CP 38', amount: '-'),
      line('3.', 'Zakat yang dibayar melalui potongan gaji', amount: m(d.zakat)),
      line('4.', 'Jumlah tuntutan potongan oleh pekerja melalui Borang TP1', amount: '-'),
      line('5.', 'Jumlah pelepasan bagi anak yang layak',
          amount: e.taxCategory == 1 || e.children == 0 ? '-' : _n(2000.0 * e.children)),
      section('E', 'CARUMAN YANG DIBAYAR OLEH PEKERJA (bahagian pekerja sahaja, RM)'),
      line('1.', 'Kumpulan Wang Simpanan / Pencen yang diluluskan: KWSP', amount: m(d.epf)),
      line('2.', 'PERKESO (PERKESO ${_n(d.socso)}${d.skbbk > 0 ? ', SKBBK ${_n(d.skbbk)}' : ''}, SIP ${_n(d.eis)})',
          amount: m(d.socso + d.skbbk + d.eis)),
      section('F', 'JUMLAH ELAUN / PERKUISIT / PEMBERIAN / MANFAAT YANG DIKECUALIKAN CUKAI (RM)'),
      line('', 'Jumlah', amount: '-'),
      if (d.openingIncluded > 0)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Text(
              'Nota: B1(a) termasuk ${_rm(d.openingIncluded)} saraan sebelum sistem ini digunakan (baki awal tahun yang direkodkan).',
              style: small),
        ),
      pw.SizedBox(height: 10),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            field('', 'Nama pegawai', c.signatoryName),
            field('', 'Jawatan', c.signatoryTitle),
            field('', 'Nama dan alamat majikan', [c.name, if (c.address.isNotEmpty) c.address].join(', ')),
            field('', 'No. telefon majikan', c.phone),
            field('', 'Tarikh', _dmy(date)),
          ]),
        ),
        if (kit.stamp != null || kit.signature != null)
          pw.SizedBox(
            width: 150,
            height: 70,
            child: pw.Stack(children: [
              if (kit.stamp != null) pw.Positioned(right: 0, top: 0, child: pw.Image(pw.MemoryImage(kit.stamp!), height: 66)),
              if (kit.signature != null) pw.Positioned(left: 0, top: 12, child: pw.Image(pw.MemoryImage(kit.signature!), height: 46)),
            ]),
          ),
      ]),
      pw.SizedBox(height: 4),
      pw.Text('Borang EA mesti diserahkan kepada pekerja selewat-lewatnya 28 Februari ${d.year + 1}.',
          style: const pw.TextStyle(fontSize: 7, color: _muted)),
    ]),
  ));
  return doc.save();
}
