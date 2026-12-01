import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../services/data_export.dart';
import '../services/platform/save_file.dart';
import '../store.dart';
import '../widgets/common.dart';

/// Managers: download all data as Excel, and the nightly backups.
class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  List<({String name, int bytes})>? backups;
  String? error;
  bool exporting = false, backingUp = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (backups == null && error == null) _load();
  }

  Future<void> _load() async {
    final store = StoreScope.of(context);
    if (!store.online) {
      setState(() => backups = []);
      return;
    }
    try {
      final list = await store.backend!.listBackups();
      if (mounted) setState(() => backups = list);
    } catch (e) {
      if (mounted) setState(() => error = 'Senarai sandaran tidak dapat dimuat. ($e)');
    }
  }

  Future<void> _export() async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => exporting = true);
    try {
      final bytes = await exportWorkbook(store);
      await saveFile(bytes, 'amin-hr-data-${ymd(store.now)}.xlsx',
          'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
      store.logAction('Eksport data Excel');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Eksport gagal: $e')));
    }
    if (mounted) setState(() => exporting = false);
  }

  Future<void> _backupNow() async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => backingUp = true);
    try {
      final name = await store.backend!.runBackup();
      messenger.showSnackBar(SnackBar(content: Text('Sandaran $name disimpan')));
      await _load();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
    if (mounted) setState(() => backingUp = false);
  }

  Future<void> _download(String name) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await store.backend!.downloadBackup(name);
      await saveFile(bytes, 'amin-hr-sandaran-$name', 'application/gzip');
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Muat turun gagal: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    String size(int b) => b >= 1048576 ? '${(b / 1048576).toStringAsFixed(1)} MB' : '${(b / 1024).ceil()} KB';
    String label(String name) {
      final d = DateTime.tryParse(name.substring(0, 10));
      return d == null ? name : longDate(d);
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Sandaran & eksport data')),
      body: PageList(children: [
        Section(
          title: 'Muat turun semua data',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Satu fail Excel: pekerja, kehadiran, permohonan, gaji, job dan roster. '
                'Untuk simpanan syarikat sendiri atau akauntan.',
                style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: exporting ? null : _export,
              icon: exporting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.table_view_outlined),
              label: const Text('Muat turun Excel'),
            ),
            const SizedBox(height: 8),
            Text('Fail ini mengandungi gaji dan No. KP. Simpan di tempat selamat.',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ),
        if (store.online)
          Section(
            title: 'Sandaran automatik',
            action: TextAction(backingUp ? 'Menyimpan…' : 'Sandaran sekarang', onPressed: () => backingUp ? null : _backupNow()),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Semua data disalin ke pelayan setiap malam pukul 2:30 pagi dan disimpan 35 hari. '
                  'Jika data terpadam atau tersilap, BinaLab boleh memulihkan dari mana-mana hari dalam senarai ini.',
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              if (error != null)
                Text(error!, style: TextStyle(color: cs.error))
              else if (backups == null)
                const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
              else if (backups!.isEmpty)
                const QuietText('Belum ada sandaran. Sandaran pertama dibuat malam ini.')
              else
                for (final b in backups!.take(35))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.inventory_2_outlined),
                    title: Text(label(b.name)),
                    subtitle: Text(size(b.bytes)),
                    trailing: IconButton(
                      tooltip: 'Muat turun',
                      icon: const Icon(Icons.download_outlined),
                      onPressed: () => _download(b.name),
                    ),
                  ),
            ]),
          ),
      ]),
    );
  }
}
