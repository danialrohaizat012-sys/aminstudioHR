import 'package:material_ui/material_ui.dart';

import 'punch_screen.dart' show fmtDistance;
import '../models.dart';
import '../store.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'punch_settings_screen.dart';

/// The company's shop branches: name, address, punch location, minimum staff.
class BranchesScreen extends StatelessWidget {
  const BranchesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final branches = store.settings.branches;
    return Scaffold(
      appBar: AppBar(title: const Text('Cawangan')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showBranchForm(context, null),
        icon: const Icon(Icons.add_business_outlined),
        label: const Text('Cawangan baharu'),
      ),
      body: PageList(children: [
        Text('Satu syarikat, satu No. majikan. Setiap cawangan ada lokasi punch sendiri; '
            'staf ditetapkan kepada satu cawangan di profil pekerja.',
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        for (var i = 0; i < branches.length; i++)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: cs.primaryContainer,
                  foregroundColor: cs.onPrimaryContainer,
                  child: const Icon(Icons.storefront_outlined),
                ),
                title: Row(children: [
                  Flexible(child: Text(branches[i].name, style: const TextStyle(fontWeight: FontWeight.w700))),
                  if (i == 0) ...[const SizedBox(width: 8), const Tag('Utama')],
                ]),
                subtitle: Text([
                  '${store.staffOf(branches[i].id).length} staf',
                  'minimum ${branches[i].minStaff} bekerja',
                  if (branches[i].address.isNotEmpty) branches[i].address,
                ].join(' · ')),
                trailing: const Icon(Icons.edit_outlined),
                onTap: () => showBranchForm(context, branches[i]),
              ),
              const Divider(height: 1),
              ListTile(
                dense: true,
                leading: Icon(branches[i].hasLocation ? Icons.where_to_vote_outlined : Icons.location_off_outlined,
                    color: statusColors(context, branches[i].hasLocation ? 'ok' : 'warn').fg),
                title: Text(branches[i].hasLocation
                    ? 'Lokasi punch ditetapkan · radius ${fmtDistance(branches[i].radiusM)}'
                    : 'Lokasi punch belum ditetapkan'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => PunchSettingsScreen(branchId: branches[i].id))),
              ),
            ]),
          ),
      ]),
    );
  }
}

Future<void> showBranchForm(BuildContext context, Branch? existing) async {
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final name = TextEditingController(text: existing?.name ?? '');
  final address = TextEditingController(text: existing?.address ?? '');
  var minStaff = existing?.minStaff ?? 1;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => AlertDialog(
        title: Text(existing == null ? 'Cawangan baharu' : 'Ubah cawangan'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: name, autofocus: existing == null, decoration: const InputDecoration(labelText: 'Nama', hintText: 'Contoh: Cawangan Pasir Mas')),
            const SizedBox(height: 8),
            TextField(controller: address, maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat')),
            const SizedBox(height: 12),
            Row(children: [
              const Expanded(child: Text('Minimum staf bekerja sehari')),
              IconButton(onPressed: minStaff > 1 ? () => set(() => minStaff--) : null, icon: const Icon(Icons.remove)),
              Text('$minStaff', style: const TextStyle(fontWeight: FontWeight.w700)),
              IconButton(onPressed: () => set(() => minStaff++), icon: const Icon(Icons.add)),
            ]),
            Text('Kalendar pasukan beri amaran jika cuti menyebabkan staf kurang daripada ini.',
                style: Theme.of(c).textTheme.bodySmall),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
              ),
          ]),
        ),
        actions: [
          if (existing != null && existing.id != store.settings.branches.first.id)
            TextButton(
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: c,
                  builder: (d) => AlertDialog(
                    title: Text('Padam ${existing.name}?'),
                    content: Text('${store.staffOf(existing.id).length} staf dan job cawangan ini akan dipindah ke '
                        '${store.settings.branches.first.name}.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Batal')),
                      FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Padam')),
                    ],
                  ),
                );
                if (ok != true) return;
                await store.deleteBranch(existing.id);
                if (c.mounted) Navigator.pop(c);
                messenger.showSnackBar(SnackBar(content: Text('${existing.name} dipadam')));
              },
              child: const Text('Padam'),
            ),
          TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
          FilledButton(
            onPressed: () async {
              final b = existing ?? Branch(id: 'b${store.newId()}', name: '');
              b
                ..name = name.text.trim()
                ..address = address.text.trim()
                ..minStaff = minStaff;
              final err = await store.saveBranch(b);
              if (err != null) {
                set(() => error = err);
                return;
              }
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Simpan'),
          ),
        ],
      ),
    ),
  );
  name.dispose();
  address.dispose();
}
