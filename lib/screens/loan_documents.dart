import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../format.dart';
import '../models.dart';
import '../services/pdf_documents.dart';
import '../services/pdf_reports.dart';
import '../store.dart';
import '../widgets/common.dart';

/// Asks for the language, then builds one PDF with the given payslips
/// (password-protected with the IC when the company has that on).
Future<void> downloadPayslips(BuildContext context, List<(String, PayLine)> slips, {bool draft = false}) async {
  if (slips.isEmpty) return;
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final l = slips.first.$2;
  final password = store.settings.protectPayslips && !draft ? payslipPassword(l.ic) : null;
  final english = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(slips.length == 1 ? 'Slip gaji ${monthLabel(slips.first.$1)}' : 'Slip gaji ${slips.length} bulan (1 PDF)',
              style: Theme.of(c).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ),
        ListTile(
          leading: const Icon(Icons.translate),
          title: const Text('Bahasa Melayu'),
          onTap: () => Navigator.pop(c, false),
        ),
        ListTile(
          leading: const Icon(Icons.language),
          title: const Text('English'),
          subtitle: const Text('Untuk bank luar negara, visa atau majikan baharu'),
          onTap: () => Navigator.pop(c, true),
        ),
        if (password != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
            child: Row(children: [
              Icon(Icons.lock_outline, size: 18, color: Theme.of(c).colorScheme.onSurfaceVariant),
              const SizedBox(width: 8),
              const Expanded(child: Text('PDF dikunci. Kata laluan: 6 digit terakhir No. Kad Pengenalan.')),
            ]),
          ),
      ]),
    ),
  );
  if (english == null) return;
  final kit = await loadPdfKit(store.settings);
  final bytes = await payslipPdf(
    kit,
    [
      for (final (month, line) in slips)
        PayslipDoc(
          company: store.settings,
          month: month,
          line: line,
          ytd: store.yearToDate(line.empId, month, current: line),
          payDate: store.payDateFor(month),
          generatedAt: store.now,
          draft: draft,
          english: english,
        ),
    ],
    password: password,
  );
  final name = l.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  final span = slips.length == 1 ? slips.first.$1 : '${slips.last.$1}-hingga-${slips.first.$1}';
  await _share(messenger, bytes, '${english ? 'payslip' : 'slip-gaji'}-$name-$span.pdf');
}

Future<void> _share(ScaffoldMessengerState messenger, Uint8List bytes, String filename) async {
  try {
    await sharePdf(bytes, filename);
  } catch (e) {
    messenger.showSnackBar(SnackBar(content: Text('PDF tidak dapat dibuka: $e')));
  }
}

/// Documents banks ask for: recent payslips in one file, Borang EA and the
/// employer's confirmation letter.
class LoanDocumentsCard extends StatelessWidget {
  const LoanDocumentsCard({super.key, required this.empId});
  final String empId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    final slips = store.payslipsOf(empId);
    final eaYears = [
      for (var y = store.now.year; y >= store.now.year - 6; y--)
        if ((y < store.now.year || store.payrun('$y-12') != null) && store.eaData(empId, y) != null) y,
    ];
    final self = store.me?.id == empId;

    Widget tile(IconData icon, String title, String subtitle, VoidCallback? onTap) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: CircleAvatar(
            backgroundColor: cs.secondaryContainer,
            foregroundColor: cs.onSecondaryContainer,
            child: Icon(icon, size: 20),
          ),
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: onTap == null ? null : const Icon(Icons.download_outlined),
          enabled: onTap != null,
          onTap: onTap,
        );

    return Section(
      title: 'Dokumen untuk pinjaman bank',
      child: Column(children: [
        tile(
          Icons.receipt_long_outlined,
          'Slip gaji 3 bulan terakhir',
          slips.isEmpty ? 'Belum ada slip dimuktamadkan' : 'Satu PDF, ${slips.take(3).length} slip',
          slips.isEmpty ? null : () => downloadPayslips(context, slips.take(3).toList()),
        ),
        tile(
          Icons.receipt_long_outlined,
          'Slip gaji 6 bulan terakhir',
          slips.length < 4 ? 'Tersedia bila ada lebih 3 slip' : 'Satu PDF, ${slips.take(6).length} slip',
          slips.length < 4 ? null : () => downloadPayslips(context, slips.take(6).toList()),
        ),
        if (eaYears.isEmpty)
          tile(Icons.description_outlined, 'Borang EA', 'Tersedia selepas gaji Disember dimuktamadkan', null)
        else
          for (final y in eaYears)
            tile(Icons.description_outlined, 'Borang EA $y', 'Penyata saraan tahunan (C.P.8A)', () => downloadEa(context, empId, y)),
        if (store.isAdmin)
          tile(Icons.mail_outline, 'Surat pengesahan majikan', 'Jawatan, tarikh mula, status dan pendapatan',
              () => showEmploymentLetter(context, empId))
        else if (self)
          tile(Icons.mail_outline, 'Surat pengesahan majikan', 'Minta daripada HR; surat ditandatangani oleh majikan', null),
      ]),
    );
  }
}

Future<void> downloadEa(BuildContext context, String empId, int year) async {
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final d = store.eaData(empId, year);
  if (d == null) return;
  final kit = await loadPdfKit(store.settings);
  final bytes = await eaFormPdf(kit, store.settings, d, date: store.now);
  final name = d.employee.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  await _share(messenger, bytes, 'borang-ea-$year-$name.pdf');
}

const _purposes = [
  ('Permohonan pinjaman perumahan', 'a housing loan application'),
  ('Permohonan pinjaman peribadi', 'a personal loan application'),
  ('Permohonan pinjaman kenderaan', 'a vehicle loan application'),
  ('Permohonan kad kredit', 'a credit card application'),
  ('Permohonan sewa rumah', 'a tenancy application'),
  ('Permohonan visa', 'a visa application'),
];

/// Manager issues the confirmation of employment and income.
Future<void> showEmploymentLetter(BuildContext context, String empId) async {
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final e = store.employeeById(empId);
  if (e == null || !store.isAdmin) return;
  var purpose = 0;
  var english = false;
  final other = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: const Text('Surat pengesahan majikan'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(e.name, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: purpose,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Tujuan'),
              items: [
                for (var i = 0; i < _purposes.length; i++) DropdownMenuItem(value: i, child: Text(_purposes[i].$1)),
                const DropdownMenuItem(value: -1, child: Text('Lain-lain')),
              ],
              onChanged: (v) => set(() => purpose = v ?? 0),
            ),
            if (purpose == -1)
              TextField(controller: other, decoration: const InputDecoration(labelText: 'Nyatakan tujuan')),
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Bahasa Melayu')),
                ButtonSegment(value: true, label: Text('English')),
              ],
              selected: {english},
              onSelectionChanged: (v) => set(() => english = v.first),
            ),
            const SizedBox(height: 12),
            if (store.settings.signatoryName.isEmpty || (store.settings.stamp == null && store.settings.signature == null))
              Text('Tip: tetapkan nama penandatangan, cop dan tandatangan di Tetapan syarikat supaya surat lengkap.',
                  style: Theme.of(c).textTheme.bodySmall),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Jana surat')),
        ],
      ),
    ),
  );
  final otherText = other.text.trim();
  other.dispose();
  if (ok != true) return;
  final avg = store.averageGross(empId);
  final purposeText = purpose == -1
      ? (otherText.isEmpty ? (english ? 'their application' : 'permohonan penama') : otherText)
      : (english ? _purposes[purpose].$2 : _purposes[purpose].$1.toLowerCase());
  final kit = await loadPdfKit(store.settings);
  final bytes = await employmentLetterPdf(
    kit,
    company: store.settings,
    employee: e,
    purpose: purposeText,
    date: store.now,
    averageGross: avg.average,
    averageMonths: avg.months,
    english: english,
  );
  store.logAction('Surat pengesahan', '${e.name} · $purposeText');
  final name = e.name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-');
  await _share(messenger, bytes, '${english ? 'employment-letter' : 'surat-pengesahan'}-$name.pdf');
}

/// Tells an employee their payslip is ready, by WhatsApp or email.
Future<void> sendPayslipNotice(BuildContext context, Employee e, String month) async {
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final link = Uri.base.origin.startsWith('http') ? Uri.base.origin : 'https://aminstudiohr.vercel.app';
  final text = 'Salam ${e.firstName}, slip gaji ${monthLabel(month)} anda dari ${store.settings.name} sudah tersedia. '
      'Buka app Amin Studio HR ($link) > Gaji untuk lihat dan muat turun.'
      '${store.settings.protectPayslips ? ' Kata laluan PDF: 6 digit terakhir No. KP anda.' : ''}';
  final phone = whatsappNumber(e.phone);
  final choice = await showModalBottomSheet<String>(
    context: context,
    showDragHandle: true,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.chat_outlined),
          title: const Text('WhatsApp'),
          subtitle: Text(phone == null ? 'Tiada nombor telefon' : '+$phone'),
          enabled: phone != null,
          onTap: () => Navigator.pop(c, 'wa'),
        ),
        ListTile(
          leading: const Icon(Icons.email_outlined),
          title: const Text('Emel'),
          subtitle: Text(e.email.isEmpty ? 'Tiada emel' : e.email),
          enabled: e.email.isNotEmpty,
          onTap: () => Navigator.pop(c, 'mail'),
        ),
      ]),
    ),
  );
  if (choice == null) return;
  final uri = choice == 'wa'
      ? Uri.parse('https://wa.me/$phone?text=${Uri.encodeComponent(text)}')
      : Uri(scheme: 'mailto', path: e.email, query: 'subject=${Uri.encodeComponent('Slip gaji ${monthLabel(month)}')}&body=${Uri.encodeComponent(text)}');
  if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
    messenger.showSnackBar(const SnackBar(content: Text('Tidak dapat membuka aplikasi')));
  }
}

/// Malaysian mobile number in international form for wa.me (60123456789),
/// or null when it does not look like a phone number.
String? whatsappNumber(String raw) {
  var d = raw.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return null;
  if (d.startsWith('0')) d = '6$d';
  if (!d.startsWith('60')) d = '60$d';
  return d.length >= 10 && d.length <= 13 ? d : null;
}
