import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../store.dart';
import '../widgets/brand.dart';
import 'pin_sheet.dart';
import '../widgets/common.dart';

/// Sign-in: pick your name, then enter your PIN. In the shared version the
/// PIN is checked on the server.
class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (store.companyEmpty) return const _CompanySetup();
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final admins = store.activeEmployees.where((e) => e.isAdmin).toList();
    final staff = store.activeEmployees.where((e) => !e.isAdmin).toList();

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(
              shrinkWrap: MediaQuery.sizeOf(context).height > 760,
              padding: const EdgeInsets.fromLTRB(20, 40, 20, 24),
              children: [
                const Row(children: [
                  Expanded(child: Align(alignment: Alignment.centerLeft, child: BrandLockup(markSize: 56))),
                  ThemeToggleButton(),
                ]),
                const SizedBox(height: 32),
                Text('Log masuk sebagai',
                    style:
                        t.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                if (store.loadError != null)
                  Card(
                    color: Theme.of(context).colorScheme.errorContainer,
                    child: Padding(padding: const EdgeInsets.all(12), child: Text(store.loadError!)),
                  ),
                Text(
                    store.isDemo
                        ? 'Versi demo: pilih akaun dan masukkan PIN demo ${HrStore.demoPin}. Tukar PIN di Profil selepas log masuk.'
                        : 'Pilih nama anda dan masukkan PIN 6 digit.',
                    style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 16),
                _group(context, 'Pengurus HR', admins),
                const SizedBox(height: 12),
                _group(context, 'Pekerja', staff),
                // Wiping data is only offered while the device holds the demo.
                if (store.isDemo) ...[
                const SizedBox(height: 24),
                Center(
                  child: TextButton(
                    onPressed: () async {
                      final ok = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: const Text('Set semula data demo?'),
                          content: const Text(
                              'Semua pekerja, kehadiran, permohonan, gaji dan PIN dalam peranti ini akan dipadam dan diganti dengan data contoh.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
                            FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Set semula')),
                          ],
                        ),
                      );
                      if (ok != true) return;
                      await store.resetDemo();
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                                content: Text('Data demo diset semula')));
                      }
                    },
                    child: const Text('Set semula data demo'),
                  ),
                ),
                Center(
                  child: TextButton.icon(
                    icon: const Icon(Icons.rocket_launch_outlined, size: 18),
                    label: const Text('Buka versi sebenar (data dikongsi semua telefon)'),
                    // The real system is the same address without ?demo.
                    onPressed: () => launchUrl(Uri.base.replace(queryParameters: {}), webOnlyWindowName: '_self'),
                  ),
                ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _group(BuildContext context, String title, List employees) {
    final store = StoreScope.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(title,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant)),
        ),
        for (final e in employees)
          ListTile(
            leading: Avatar(e),
            title: Text(e.name,
                style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text('${e.position} · ${e.dept}'),
            trailing: store.needsPin(e.id)
                ? const Tag('Cipta PIN')
                : store.lockMinutesLeft(e.id) > 0
                    ? const Icon(Icons.lock_clock_outlined)
                    : const Icon(Icons.chevron_right),
            onTap: () => showPinSheet(context, e),
          ),
      ]),
    );
  }
}

/// Shared version with an empty server: create the company and its first
/// manager, who is signed in straight away.
class _CompanySetup extends StatefulWidget {
  const _CompanySetup();
  @override
  State<_CompanySetup> createState() => _CompanySetupState();
}

class _CompanySetupState extends State<_CompanySetup> {
  final code = TextEditingController();
  final company = TextEditingController(text: 'Amin Photo Studio');
  final manager = TextEditingController();
  final pin = TextEditingController();
  final pin2 = TextEditingController();
  String? error;
  bool busy = false;

  @override
  void dispose() {
    for (final c in [code, company, manager, pin, pin2]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _go() async {
    final store = StoreScope.of(context);
    if (company.text.trim().isEmpty || manager.text.trim().isEmpty) {
      setState(() => error = 'Isi nama syarikat dan nama pengurus.');
      return;
    }
    if (pin.text != pin2.text) {
      setState(() => error = 'PIN tidak sepadan.');
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    final err = await store.setUpCompany(manager.text, company.text, pin.text, setupCode: code.text);
    if (!mounted) return;
    setState(() {
      busy = false;
      error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    InputDecoration pinDeco(String label) => InputDecoration(labelText: label, counterText: '');
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: ListView(shrinkWrap: true, padding: const EdgeInsets.fromLTRB(20, 32, 20, 24), children: [
              const BrandLockup(markSize: 56),
              const SizedBox(height: 28),
              Text('Sediakan syarikat', style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(
                  StoreScope.of(context).employees.isEmpty
                      ? 'Pelayan syarikat masih kosong. Cipta akaun pengurus pertama; pekerja lain ditambah selepas ini.'
                      : 'Senarai ${StoreScope.of(context).employees.length} pekerja sudah dimasukkan. Cipta akaun pengurus '
                          'pertama, kemudian lengkapkan gaji dan tarikh mula setiap pekerja.',
                  style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 20),
              TextField(
                  controller: code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(labelText: 'Kod persediaan', helperText: 'Diberi oleh pembangun sistem')),
              const SizedBox(height: 12),
              TextField(controller: company, decoration: const InputDecoration(labelText: 'Nama syarikat')),
              const SizedBox(height: 12),
              TextField(controller: manager, decoration: const InputDecoration(labelText: 'Nama penuh pengurus / pemilik')),
              const SizedBox(height: 12),
              TextField(
                  controller: pin,
                  obscureText: true,
                  maxLength: 6,
                  keyboardType: TextInputType.number,
                  decoration: pinDeco('PIN 6 digit')),
              const SizedBox(height: 12),
              TextField(
                  controller: pin2,
                  obscureText: true,
                  maxLength: 6,
                  keyboardType: TextInputType.number,
                  decoration: pinDeco('Ulang PIN')),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(error!, style: TextStyle(color: cs.error)),
                ),
              const SizedBox(height: 20),
              FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: busy ? null : _go,
                child: busy
                    ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Text('Cipta syarikat'),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
