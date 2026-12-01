
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../models.dart';
import '../services/platform/save_file.dart';
import '../services/punch_devices.dart';
import '../store.dart';
import '../theme.dart';

/// A titled card. Most screens are a column of these.
class Section extends StatelessWidget {
  const Section(
      {super.key,
      required this.title,
      this.action,
      required this.child,
      this.padding});

  final String title;
  final Widget? action;
  final Widget child;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: padding ?? const EdgeInsets.fromLTRB(16, 14, 16, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(children: [
              Expanded(
                  child: Text(title,
                      style:
                          t.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
              if (action != null) action!,
            ]),
            const SizedBox(height: 8),
            child,
          ],
        ),
      ),
    );
  }
}

class TextAction extends StatelessWidget {
  const TextAction(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text(label),
      );
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final ReqStatus status;

  @override
  Widget build(BuildContext context) {
    final tone = switch (status) {
      ReqStatus.pending => 'warn',
      ReqStatus.approved => 'ok',
      ReqStatus.rejected => 'bad',
    };
    return Tag(status.label, tone: tone);
  }
}

class Tag extends StatelessWidget {
  const Tag(this.label, {super.key, this.tone = 'mute'});
  final String label;
  final String tone;

  @override
  Widget build(BuildContext context) {
    final c = statusColors(context, tone);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration:
          BoxDecoration(color: c.bg, borderRadius: BorderRadius.circular(99)),
      child: Text(label,
          style: Theme.of(context)
              .textTheme
              .labelSmall
              ?.copyWith(color: c.fg, fontWeight: FontWeight.w700)),
    );
  }
}

class Avatar extends StatelessWidget {
  const Avatar(this.employee, {super.key, this.radius = 18});
  final Employee? employee;
  final double radius;

  static const _shades = [
    Color(0xFF141414),
    Color(0xFFC21F17),
    Color(0xFF3A3A3A),
    Color(0xFF8A5A00),
    Color(0xFF5B5B5B),
    Color(0xFF9E2A1E),
  ];

  @override
  Widget build(BuildContext context) {
    final e = employee;
    if (e?.photo != null) {
      return RefAvatar(e!.photo!, radius: radius, fallback: _initials(e));
    }
    return _initials(e);
  }

  Widget _initials(Employee? e) {
    final color = _shades[(e?.id.hashCode ?? 0).abs() % _shades.length];
    return CircleAvatar(
      radius: radius,
      backgroundColor: color,
      child: Text(
        e?.initials ?? '?',
        style: TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
            fontSize: radius * .72),
      ),
    );
  }
}

/// A row of figures inside one card, divided by hairlines.
class FigureStrip extends StatelessWidget {
  const FigureStrip({super.key, required this.items});
  final List<Figure> items;

  @override
  Widget build(BuildContext context) {
    final line = Theme.of(context).colorScheme.outlineVariant;
    final rows = <List<Figure>>[];
    for (var i = 0; i < items.length; i += 2) {
      rows.add(items.sublist(i, i + 2 > items.length ? items.length : i + 2));
    }
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var r = 0; r < rows.length; r++) ...[
            if (r > 0) Divider(height: 1, color: line),
            IntrinsicHeight(
              child: Row(children: [
                for (var c = 0; c < rows[r].length; c++) ...[
                  if (c > 0) VerticalDivider(width: 1, color: line),
                  Expanded(child: rows[r][c]),
                ],
                if (rows[r].length == 1) const Expanded(child: SizedBox()),
              ]),
            ),
          ],
        ],
      ),
    );
  }
}

class Figure extends StatelessWidget {
  const Figure(
      {super.key,
      required this.label,
      required this.value,
      this.note,
      this.onTap,
      this.progress});
  final String label, value;
  final String? note;
  final VoidCallback? onTap;
  final double? progress;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          const SizedBox(height: 2),
          Text(value,
              style: t.titleLarge
                  ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.3)),
          if (progress != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 5,
                  backgroundColor: cs.surfaceContainer),
            ),
          ],
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note!,
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ],
        ]),
      ),
    );
  }
}

/// Snackbar with a Batal button, used after quick actions instead of an
/// "are you sure" dialog.
void showUndo(BuildContext context, String message, Future<void> Function() undo) {
  final m = ScaffoldMessenger.of(context);
  m.hideCurrentSnackBar();
  m.showSnackBar(SnackBar(content: Text(message), action: SnackBarAction(label: 'Batal', onPressed: () => undo())));
}

/// An image held as base64 (demo, or just taken) or as a file on the server
/// (`sb:path`), loaded once and cached.
class RefImage extends StatelessWidget {
  const RefImage(this.ref, {super.key, this.width, this.height, this.fit});
  final String ref;
  final double? width, height;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context) {
    Widget img(Uint8List b) => Image.memory(b, width: width, height: height, fit: fit, gaplessPlayback: true);
    final ready = ImageRefs.now(ref);
    if (ready != null) return img(ready);
    return FutureBuilder<Uint8List?>(
      future: ImageRefs.load(ref),
      builder: (context, snap) => snap.data != null
          ? img(snap.data!)
          : SizedBox(
              width: width,
              height: height,
              child: Center(
                child: snap.connectionState == ConnectionState.done
                    ? const Icon(Icons.broken_image_outlined)
                    : const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              ),
            ),
    );
  }
}

/// Circle photo from a [RefImage]-style reference, with [fallback] while it loads.
class RefAvatar extends StatelessWidget {
  const RefAvatar(this.ref, {super.key, required this.radius, required this.fallback});
  final String ref;
  final double radius;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final ready = ImageRefs.now(ref);
    if (ready != null) return CircleAvatar(radius: radius, backgroundImage: MemoryImage(ready));
    return FutureBuilder<Uint8List?>(
      future: ImageRefs.load(ref),
      builder: (context, snap) =>
          snap.data != null ? CircleAvatar(radius: radius, backgroundImage: MemoryImage(snap.data!)) : fallback,
    );
  }
}

/// "Semua / Cawangan A / Cawangan B" chips bound to the store's branch
/// filter. Shows nothing for a single-branch company.
class BranchFilterBar extends StatelessWidget {
  const BranchFilterBar({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (!store.settings.multiBranch) return const SizedBox.shrink();
    Widget chip(String? id, String label) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(label),
            selected: store.branchFilter == id,
            showCheckmark: false,
            avatar: id == null ? const Icon(Icons.store_mall_directory_outlined, size: 18) : null,
            onSelected: (_) => store.setBranchFilter(id),
          ),
        );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(children: [
        chip(null, 'Semua cawangan'),
        for (final b in store.settings.branches) chip(b.id, b.name),
      ]),
    );
  }
}

/// Small branch label; empty for a single-branch company.
class BranchTag extends StatelessWidget {
  const BranchTag(this.employee, {super.key});
  final Employee? employee;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    if (!store.settings.multiBranch || employee == null) return const SizedBox.shrink();
    return Tag(store.branchOf(employee!).name);
  }
}

/// Friendly empty state: icon, one line, and the next thing to do.
class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.icon, required this.title, this.message, this.action});
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 8),
      child: Column(children: [
        Container(
          width: 56,
          height: 56,
          decoration: BoxDecoration(color: cs.surfaceContainerHighest, shape: BoxShape.circle),
          child: Icon(icon, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        Text(title, textAlign: TextAlign.center, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(message!, textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        if (action != null) Padding(padding: const EdgeInsets.only(top: 12), child: action!),
      ]),
    );
  }
}

class QuietText extends StatelessWidget {
  const QuietText(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Text(text,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );
}

/// Title line for a request, used in lists across the app.
String requestTitle(HrRequest r) => switch (r.kind) {
      ReqKind.leave =>
        '${r.leaveType}${r.halfDay == null ? '' : r.halfDay == 'am' ? ' (pagi)' : ' (petang)'} · ${daysLabel(r.days)}',
      ReqKind.claim => 'Tuntutan ${rm(r.amount)}',
      ReqKind.overtime =>
        'Lebih masa ${r.hours.toStringAsFixed(r.hours % 1 == 0 ? 0 : 1)} jam',
    };

String requestDetail(HrRequest r) => switch (r.kind) {
      ReqKind.leave => r.from == r.to
          ? fmtDate(r.from)
          : '${fmtShort(r.from)} – ${fmtDate(r.to)}',
      ReqKind.claim => '${r.category} · ${fmtDate(r.date)}',
      ReqKind.overtime => '${fmtDate(r.date)} · ${r.rate}×',
    };

IconData requestIcon(ReqKind k) => switch (k) {
      ReqKind.leave => Icons.event_available_outlined,
      ReqKind.claim => Icons.receipt_long_outlined,
      ReqKind.overtime => Icons.more_time_outlined,
    };

/// Pending request row with approve / reject, used on the manager home and
/// in the approvals inbox.
class ApprovalTile extends StatelessWidget {
  const ApprovalTile(this.r, {super.key, this.showBalance = false, this.swipe = false});
  final HrRequest r;
  final bool showBalance;

  /// Swipe right to approve, left to reject (with a reason).
  final bool swipe;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final tile = _tile(context);
    if (!swipe || r.empId == store.me?.id) return tile;
    Widget bg(Alignment a, Color bg, Color fg, IconData icon, String label) => Container(
          alignment: a,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, color: fg),
            const SizedBox(width: 8),
            Text(label, style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
          ]),
        );
    final ok = statusColors(context, 'ok'), bad = statusColors(context, 'bad');
    return Dismissible(
      key: ValueKey('swipe_${r.id}'),
      background: bg(Alignment.centerLeft, ok.bg, ok.fg, Icons.check, 'Lulus'),
      secondaryBackground: bg(Alignment.centerRight, bad.bg, bad.fg, Icons.close, 'Tolak'),
      confirmDismiss: (dir) =>
          _decide(context, dir == DismissDirection.startToEnd ? ReqStatus.approved : ReqStatus.rejected),
      child: tile,
    );
  }

  Widget _tile(BuildContext context) {
    final store = StoreScope.of(context);
    final e = store.employeeById(r.empId);
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    String? balanceNote, receipt;
    var overdraw = false;
    if (showBalance && r.kind == ReqKind.leave) {
      final b = store.leaveBalance(r.empId, r.leaveType!);
      if (b != null) {
        balanceNote = 'Baki selepas: ${daysLabel(b - r.days)}';
        overdraw = b - r.days < 0;
      }
    }
    if (showBalance && r.kind == ReqKind.overtime) {
      final month = (r.date ?? '').substring(0, 7);
      final total = store.overtimeHours(r.empId, month);
      overdraw = total > HrStore.overtimeCapHours;
      balanceNote = 'Anggaran bayaran ${rm(store.overtimePay(r))} · '
          '${total.toStringAsFixed(1)} / ${HrStore.overtimeCapHours.toInt()} jam OT bulan ini'
          '${overdraw ? ' (melebihi had Akta Kerja)' : ''}';
    }
    receipt = r.receipt;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Avatar(e),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                  store.settings.multiBranch && e != null
                      ? '${store.nameOf(r.empId)} · ${store.branchOf(e).name}'
                      : store.nameOf(r.empId),
                  style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              Text(requestTitle(r), style: t.bodyMedium),
              Text(requestDetail(r),
                  style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              if (r.note.isNotEmpty)
                Text('“${r.note}”',
                    style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              if (receipt != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: AttachmentLink(receipt, label: r.kind == ReqKind.leave ? 'MC' : 'resit', name: store.nameOf(r.empId), date: r.from ?? r.date),
                ),
              if (balanceNote != null)
                Text(balanceNote,
                    style: t.bodySmall?.copyWith(
                        color: overdraw
                            ? statusColors(context, 'bad').fg
                            : cs.onSurfaceVariant,
                        fontWeight: overdraw ? FontWeight.w700 : null)),
            ]),
          ),
          Text(ago(r.createdAt),
              style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        ]),
        const SizedBox(height: 8),
        if (r.empId == store.me?.id)
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Text(
                'Permohonan anda sendiri. Pengurus lain perlu membuat keputusan.',
                style: t.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant, fontStyle: FontStyle.italic)),
          )
        else
          Padding(
            padding: const EdgeInsets.only(left: 48),
            child: Row(children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () => _decide(context, ReqStatus.rejected),
                  style: OutlinedButton.styleFrom(
                      foregroundColor: statusColors(context, 'bad').fg),
                  child: const Text('Tolak'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: () => _decide(context, ReqStatus.approved),
                  child: const Text('Lulus'),
                ),
              ),
            ]),
          ),
      ]),
    );
  }

  Future<bool> _decide(BuildContext context, ReqStatus s) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final name = store.nameOf(r.empId);
    var note = '';
    if (s == ReqStatus.rejected) {
      final ctl = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text('Tolak ${r.kind.label.toLowerCase()} $name?'),
          content: TextField(
            controller: ctl,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Sebab (pekerja akan nampak)',
              hintText: 'Contoh: kedai kekurangan staf pada tarikh ini',
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Batal')),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Tolak')),
          ],
        ),
      );
      note = ctl.text;
      ctl.dispose();
      if (ok != true) return false;
    }
    final err = await store.decide(r.id, s, note: note);
    if (err != null) {
      messenger.showSnackBar(SnackBar(content: Text(err)));
      return false;
    }
    HapticFeedback.lightImpact();
    messenger.showSnackBar(SnackBar(
      content: Text('${r.kind.label} $name ${s == ReqStatus.approved ? 'diluluskan' : 'ditolak'}'
          '${r.payMonth != null ? '. Dibayar dalam gaji ${monthLabel(r.payMonth!)} (bulan asal sudah dimuktamadkan).' : ''}'),
      action: SnackBarAction(
          label: 'Batal',
          onPressed: () async {
            final err = await store.undoDecision(r.id);
            if (err != null) messenger.showSnackBar(SnackBar(content: Text(err)));
          }),
    ));
    return true;
  }
}

/// Put one of these in a [PageList] to split it into two columns on wide
/// screens. On phones it is ignored and the page stays a single column.
class ColumnBreak extends StatelessWidget {
  const ColumnBreak({super.key});
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// Standard scrolling page body. Content is centred and capped at
/// [maxWidth] so it does not stretch across a desktop monitor; pages that
/// include a [ColumnBreak] become two columns from 1000 px.
class PageList extends StatelessWidget {
  const PageList(
      {super.key, required this.children, this.onRefresh, this.maxWidth = 760});
  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final double maxWidth;

  static const gap = 12.0;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      final breakAt = children.indexWhere((w) => w is ColumnBreak);
      final twoCol = breakAt >= 0 && box.maxWidth >= 1000;
      final cap = twoCol ? 1180.0 : maxWidth;
      final side = ((box.maxWidth - cap) / 2).clamp(16.0, double.infinity);
      final padding =
          EdgeInsets.fromLTRB(side, box.maxWidth >= 840 ? 16 : 8, side, 96);
      final items = children.where((w) => w is! ColumnBreak).toList();

      Widget column(List<Widget> ws) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < ws.length; i++) ...[
                if (i > 0) const SizedBox(height: gap),
                ws[i]
              ],
            ],
          );

      final Widget list = twoCol
          ? ListView(padding: padding, children: [
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 11, child: column(children.sublist(0, breakAt))),
                const SizedBox(width: 16),
                Expanded(flex: 9, child: column(children.sublist(breakAt + 1))),
              ]),
            ])
          : ListView.separated(
              padding: padding,
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: gap),
              itemBuilder: (_, i) => items[i],
            );
      return onRefresh == null
          ? list
          : RefreshIndicator(onRefresh: onRefresh!, child: list);
    });
  }
}

/// Avatar with a camera badge; tapping offers camera, gallery or removal.
class EditableAvatar extends StatelessWidget {
  const EditableAvatar({super.key, required this.employee, this.radius = 30});
  final Employee employee;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      customBorder: const CircleBorder(),
      onTap: () => _pick(context),
      child: Stack(clipBehavior: Clip.none, children: [
        Avatar(employee, radius: radius),
        Positioned(
          right: -2,
          bottom: -2,
          child: Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(color: cs.primary, shape: BoxShape.circle, border: Border.all(color: cs.surface, width: 2)),
            child: Icon(Icons.photo_camera, size: radius * .38, color: cs.onPrimary),
          ),
        ),
      ]),
    );
  }

  Future<void> _pick(BuildContext context) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Ambil gambar'), onTap: () => Navigator.pop(c, 'camera')),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Pilih dari galeri'), onTap: () => Navigator.pop(c, 'gallery')),
          if (employee.photo != null)
            ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Buang gambar'), onTap: () => Navigator.pop(c, 'remove')),
          const SizedBox(height: 8),
        ]),
      ),
    );
    if (choice == null) return;
    if (choice == 'remove') {
      await store.setProfilePhoto(employee.id, null);
      return;
    }
    final p = await punchDevices.profilePhoto(camera: choice == 'camera');
    if (p == null) return;
    await store.setProfilePhoto(employee.id, p);
    messenger.showSnackBar(const SnackBar(content: Text('Gambar profil dikemas kini')));
  }
}

/// Cerah / Gelap / Ikut sistem, remembered on this device.
class ThemePicker extends StatelessWidget {
  const ThemePicker({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return SegmentedButton<String>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: 'light', icon: Icon(Icons.light_mode_outlined), label: Text('Cerah')),
        ButtonSegment(value: 'dark', icon: Icon(Icons.dark_mode_outlined), label: Text('Gelap')),
        ButtonSegment(value: 'system', icon: Icon(Icons.brightness_auto_outlined), label: Text('Sistem')),
      ],
      selected: {store.themeChoice},
      onSelectionChanged: (v) => store.setTheme(v.first),
    );
  }
}

/// One-tap light/dark switch for app bars.
class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return IconButton(
      tooltip: dark ? 'Mod cerah' : 'Mod gelap',
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      onPressed: () => store.setTheme(dark ? 'light' : 'dark'),
    );
  }
}


/// A claim receipt or leave MC: tap to see the photo, or save the PDF.
class AttachmentLink extends StatelessWidget {
  const AttachmentLink(this.ref, {super.key, required this.label, this.name = '', this.date});
  final String ref;
  final String label; // 'MC' or 'resit'
  final String name;
  final String? date;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final pdf = isPdfAttachment(ref);
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () async {
        if (!pdf) {
          await showDialog<void>(
            context: context,
            builder: (c) => Dialog(clipBehavior: Clip.antiAlias, child: InteractiveViewer(child: RefImage(ref))),
          );
          return;
        }
        final messenger = ScaffoldMessenger.of(context);
        final bytes = await ImageRefs.load(ref);
        if (bytes == null) {
          messenger.showSnackBar(const SnackBar(content: Text('Tidak dapat memuat fail. Semak internet.')));
          return;
        }
        final file = [label.toUpperCase(), name, date].whereType<String>().where((x) => x.isNotEmpty).join(' ');
        await saveFile(bytes, '${file.replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '').trim()}.pdf', 'application/pdf');
      },
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        if (pdf)
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(color: cs.errorContainer, borderRadius: BorderRadius.circular(8)),
            child: Icon(Icons.picture_as_pdf_outlined, color: cs.onErrorContainer),
          )
        else
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: RefImage(ref, width: 44, height: 44, fit: BoxFit.cover),
          ),
        const SizedBox(width: 8),
        Text(pdf ? 'Buka $label (PDF)' : 'Lihat $label', style: t.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
      ]),
    );
  }
}
