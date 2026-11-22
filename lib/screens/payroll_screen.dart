import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../store.dart';
import '../theme.dart';
import '../services/pdf_reports.dart';
import '../widgets/common.dart';
import 'loan_documents.dart';
import 'year_summary_screen.dart';
import 'payslips_screen.dart';

class PayrollScreen extends StatefulWidget {
  const PayrollScreen({super.key});
  @override
  State<PayrollScreen> createState() => _PayrollScreenState();
}

class _PayrollScreenState extends State<PayrollScreen> {
  late String month = ym(DateTime.now());

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final run = store.payrun(month);
    final allLines = run?.lines ?? store.draftLines(month);
    final lines = allLines.where((l) => store.inFilter(l.empId)).toList();
    double sum(double Function(dynamic) f) => lines.fold(0.0, (s, l) => s + f(l));
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Penggajian'), actions: [
        IconButton(
          tooltip: 'Ringkasan tahunan (Borang EA)',
          icon: const Icon(Icons.summarize_outlined),
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const YearSummaryScreen())),
        ),
        IconButton(
          tooltip: 'PDF ringkasan gaji dan bayaran bank',
          icon: const Icon(Icons.picture_as_pdf_outlined),
          onPressed: lines.isEmpty
              ? null
              : () async => sharePdf(
                  await payrollPdf(store.settings.name, month, lines,
                      finalised: run != null, kit: await loadPdfKit(store.settings)),
                  'gaji-$month.pdf'),
        ),
      ]),
      body: PageList(children: [
        const BranchFilterBar(),
        Row(children: [
          IconButton(onPressed: () => setState(() => month = addMonths(month, -1)), icon: const Icon(Icons.chevron_left)),
          Expanded(
            child: Column(children: [
              Text(monthLabel(month), style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Tag(run == null ? 'Draf' : 'Dimuktamadkan ${fmtDate(ymd(run.createdAt))}', tone: run == null ? 'warn' : 'ok'),
            ]),
          ),
          IconButton(onPressed: () => setState(() => month = addMonths(month, 1)), icon: const Icon(Icons.chevron_right)),
        ]),
        if (run == null)
          Builder(builder: (context) {
            final missing = store.missingPayHistory(month);
            if (missing.isEmpty) return const SizedBox.shrink();
            final warn = statusColors(context, 'warn');
            return Card(
              color: warn.bg,
              child: ListTile(
                leading: Icon(Icons.info_outline, color: warn.fg),
                title: const Text('PCB perlukan rekod gaji awal tahun'),
                subtitle: Text('${missing.map((e) => e.firstName).join(', ')}: ada bulan tahun ini yang belum dimuktamadkan dalam sistem. '
                    'Isi "Pendapatan awal tahun" di profil pekerja (dari slip gaji lama), atau muktamadkan bulan sebelumnya dahulu.'),
              ),
            );
          }),
        FigureStrip(items: [
          Figure(label: 'Bersih dibayar', value: rm(sum((l) => l.net))),
          Figure(label: 'Gaji kasar', value: rm(sum((l) => l.gross))),
          Figure(label: 'KWSP majikan', value: rm(sum((l) => l.epfEr))),
          Figure(label: 'PCB dipotong', value: rm(sum((l) => l.pcb))),
        ]),
        if (store.settings.multiBranch && store.branchFilter == null && allLines.isNotEmpty)
          Section(
            title: 'Kos gaji ikut cawangan',
            child: Column(children: [
              for (final b in store.settings.branches)
                Builder(builder: (context) {
                  final ls = allLines.where((l) {
                    final e = store.employeeById(l.empId);
                    return e != null && store.branchOf(e).id == b.id;
                  }).toList();
                  final cost = ls.fold(0.0, (t, l) => t + l.employerCost);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.storefront_outlined),
                    title: Text(b.name),
                    subtitle: Text('${ls.length} pekerja · bersih ${rm(ls.fold(0.0, (t, l) => t + l.net))}'),
                    trailing: Text(rm(cost), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                    onTap: () => store.setBranchFilter(b.id),
                  );
                }),
              Text('Kos majikan = gaji kasar + caruman majikan + tuntutan.', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: lines.isEmpty
              ? const Padding(padding: EdgeInsets.all(24), child: Text('Tiada pekerja bergaji untuk dikira.'))
              : Column(children: [
                  for (var i = 0; i < lines.length; i++) ...[
                    if (i > 0) const Divider(indent: 68),
                    ListTile(
                      leading: Avatar(store.employeeById(lines[i].empId)),
                      title: Text(lines[i].name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(
                        'Kasar ${rm(lines[i].gross)}${lines[i].overtime > 0 ? ' · OT ${rm(lines[i].overtime)}' : ''}'
                        '${lines[i].bonus + lines[i].commission + lines[i].jobCommission > 0 ? ' · bonus/komisen ${rm(lines[i].bonus + lines[i].commission + lines[i].jobCommission)}' : ''}'
                        '${lines[i].otherDeduction > 0 ? ' · potongan ${rm(lines[i].otherDeduction)}' : ''}'
                        '${lines[i].claims > 0 ? ' · tuntutan ${rm(lines[i].claims)}' : ''}',
                        style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                      ),
                      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                        Text(rm(lines[i].net), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                        if (run != null && store.employeeById(lines[i].empId) != null)
                          IconButton(
                            tooltip: 'Beritahu pekerja (WhatsApp / emel)',
                            icon: const Icon(Icons.send_outlined, size: 20),
                            onPressed: () => sendPayslipNotice(context, store.employeeById(lines[i].empId)!, month),
                          ),
                      ]),
                      onTap: () => Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => PayslipDetail(month: month, line: lines[i], draft: run == null))),
                    ),
                  ],
                ]),
        ),
        if (run == null)
          FilledButton.icon(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: allLines.isEmpty
                ? null
                : () => _confirm(context, allLines.length, allLines.fold(0.0, (t, l) => t + l.net)),
            icon: const Icon(Icons.check),
            label: Text(store.settings.multiBranch && store.branchFilter != null
                ? 'Muktamadkan semua cawangan (${allLines.length} pekerja)'
                : 'Muktamadkan dan keluarkan slip'),
          )
        else
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              final err = await store.reopenPayroll(month);
              messenger.showSnackBar(SnackBar(content: Text(err ?? 'Gaji ${monthLabel(month)} dibuka semula sebagai draf')));
            },
            child: const Text('Buka semula sebagai draf'),
          ),
        Text(
          'KWSP ikut Jadual Ketiga (1 Okt 2025); PERKESO, SKBBK dan SIP ikut jadual caruman PERKESO (siling RM6,000); '
          'PCB ikut Spesifikasi Pengiraan Berkomputer PCB LHDN 2026 (kategori, anak, zakat dan pendapatan terkumpul). '
          'OT tidak dikenakan KWSP; bonus tidak dikenakan PERKESO/SIP. OT ikut ORP = gaji pokok ÷ 26 ÷ 8.',
          style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ]),
    );
  }

  Future<void> _confirm(BuildContext context, int n, double net) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text('Muktamadkan gaji ${monthLabel(month)}?'),
        content: Text('$n slip gaji akan dikeluarkan kepada pekerja. Jumlah bersih ${rm(net)}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Muktamadkan')),
        ],
      ),
    );
    if (ok != true) return;
    final err = await store.finalizePayroll(month);
    messenger.showSnackBar(SnackBar(content: Text(err ?? 'Gaji ${monthLabel(month)} dimuktamadkan')));
  }
}
