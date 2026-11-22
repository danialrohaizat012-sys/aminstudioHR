import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models.dart';
import '../store.dart';
import '../widgets/common.dart';

/// Pinned first, then newest. Employees only see company-wide notices and
/// their own branch's.
List<Announcement> sortedAnnouncements(HrStore store) => [
      ...(store.isAdmin || store.me == null ? store.announcements : store.announcementsFor(store.me!))
    ]
  ..sort((a, b) {
    if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
    return b.createdAt.compareTo(a.createdAt);
  });

class AnnouncementItem extends StatelessWidget {
  const AnnouncementItem(this.a, {super.key, this.onDelete});
  final Announcement a;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(a.title, style: t.bodyLarge?.copyWith(fontWeight: FontWeight.w600))),
          if (a.pinned) Text('Disemat', style: t.labelSmall?.copyWith(color: cs.primary, fontWeight: FontWeight.w700)),
          if (onDelete != null)
            IconButton(
              tooltip: 'Padam',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.delete_outline, size: 20),
              onPressed: onDelete,
            ),
        ]),
        const SizedBox(height: 2),
        if (a.branchId != null)
          Builder(builder: (context) {
            final store = StoreScope.of(context);
            return Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Tag('Untuk ${store.settings.branchById(a.branchId).name}'),
            );
          }),
        Text(a.body, style: t.bodyMedium),
        const SizedBox(height: 2),
        Text(fmtDate(ymd(a.createdAt)), style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
      ]),
    );
  }
}

class AnnouncementsScreen extends StatelessWidget {
  const AnnouncementsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final list = sortedAnnouncements(store);
    return Scaffold(
      appBar: AppBar(title: const Text('Pengumuman')),
      floatingActionButton: store.isAdmin
          ? FloatingActionButton.extended(
              onPressed: () => showAnnouncementForm(context),
              icon: const Icon(Icons.add),
              label: const Text('Pengumuman baru'),
            )
          : null,
      body: PageList(children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: list.isEmpty
                ? const QuietText('Belum ada pengumuman.')
                : Column(children: [
                    for (var i = 0; i < list.length; i++) ...[
                      if (i > 0) const Divider(),
                      AnnouncementItem(
                        list[i],
                        onDelete: !store.isAdmin
                            ? null
                            : () async {
                                final ok = await showDialog<bool>(
                                  context: context,
                                  builder: (c) => AlertDialog(
                                    title: const Text('Padam pengumuman?'),
                                    content: Text('“${list[i].title}” akan hilang untuk semua pekerja.'),
                                    actions: [
                                      TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Batal')),
                                      FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Padam')),
                                    ],
                                  ),
                                );
                                if (ok == true) await store.deleteAnnouncement(list[i].id);
                              },
                      ),
                    ],
                  ]),
          ),
        ),
      ]),
    );
  }
}

Future<void> showAnnouncementForm(BuildContext context) {
  final title = TextEditingController();
  final body = TextEditingController();
  var pinned = false;
  String? branch;
  final store = StoreScope.of(context);
  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (c) => StatefulBuilder(
      builder: (c, set) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(c).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pengumuman baru', style: Theme.of(c).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
          const SizedBox(height: 16),
          TextField(controller: title, decoration: const InputDecoration(labelText: 'Tajuk')),
          const SizedBox(height: 12),
          TextField(controller: body, minLines: 3, maxLines: 6, decoration: const InputDecoration(labelText: 'Isi')),
          if (store.settings.multiBranch) ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: branch,
              decoration: const InputDecoration(labelText: 'Untuk'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Semua pekerja')),
                for (final b in store.settings.branches) DropdownMenuItem(value: b.id, child: Text('Staf ${b.name} sahaja')),
              ],
              onChanged: (v) => set(() => branch = v),
            ),
          ],
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: pinned,
            onChanged: (v) => set(() => pinned = v),
            title: const Text('Sematkan di atas'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            onPressed: () async {
              if (title.text.trim().isEmpty || body.text.trim().isEmpty) return;
              await store.postAnnouncement(title.text.trim(), body.text.trim(), pinned, branchId: branch);
              if (c.mounted) Navigator.pop(c);
            },
            child: const Text('Terbitkan'),
          ),
        ]),
      ),
    ),
  );
}
