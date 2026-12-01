import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../format.dart';
import '../store.dart';
import '../widgets/common.dart';
import 'announcements_screen.dart';
import 'audit_screen.dart';
import 'backup_screen.dart';
import 'branches_screen.dart';
import 'jobs_screen.dart';
import 'punch_settings_screen.dart';
import 'roster_screen.dart';
import 'setup_screens.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final me = store.me!;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;

    Widget kv(String k, String v) => ListTile(
          dense: true,
          title: Text(k, style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          subtitle: Text(v.isEmpty ? '—' : v, style: t.bodyLarge),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Profil')),
      body: PageList(children: [
        Row(children: [
          EditableAvatar(employee: me, radius: 34),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(me.name, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              Text('${me.position} · ${me.dept}', style: t.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
            ]),
          ),
        ]),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            kv('Syarikat', store.settings.name),
            kv('Mula kerja', '${fmtDate(ymd(me.joinDate))} · ${tenure(me.joinDate)}'),
            kv('Emel', me.email),
            kv('Telefon', me.phone),
            kv('Bank', '${me.bank} ${me.bankAcc}'.trim()),
          ]),
        ),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.password_outlined),
              title: const Text('Tukar PIN'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _changePin(context),
            ),
            const Divider(indent: 56),
            ListTile(
              leading: const Icon(Icons.campaign_outlined),
              title: const Text('Pengumuman'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AnnouncementsScreen())),
            ),
            if (store.isAdmin) ...[
              const Divider(indent: 56),
              ListTile(
                leading: const Icon(Icons.history),
                title: const Text('Log audit'),
                subtitle: Text('${store.audit.length} rekod tindakan pengurus'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AuditScreen())),
              ),
              const Divider(indent: 56),
              ListTile(
                leading: const Icon(Icons.cloud_download_outlined),
                title: const Text('Sandaran & eksport data'),
                subtitle: const Text('Excel semua data, sandaran harian'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BackupScreen())),
              ),
              const Divider(indent: 56),
              ListTile(
                leading: const Icon(Icons.tune),
                title: const Text('Tetapan syarikat'),
                subtitle: Text('Waktu mula ${store.settings.startTime} · '
                    '${store.settings.multiBranch ? '${store.settings.branches.length} cawangan' : store.settings.hasOffice ? 'radius ${store.settings.radiusM.round()} m' : 'lokasi kedai belum ditetapkan'}'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SettingsScreen())),
              ),
            ],
          ]),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Paparan', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              Text('Disimpan dalam peranti ini', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 12),
              const ThemePicker(),
            ]),
          ),
        ),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(48)),
          onPressed: store.signOut,
          icon: const Icon(Icons.logout),
          label: const Text('Log keluar'),
        ),
      ]),
    );
  }
}

Future<void> _changePin(BuildContext context) async {
  final store = StoreScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final old = TextEditingController(), next = TextEditingController(), again = TextEditingController();
  String? error;
  await showDialog<void>(
    context: context,
    builder: (c) => StatefulBuilder(
      builder: (c, set) {
        InputDecoration dec(String l) => InputDecoration(labelText: l, counterText: '');
        Widget f(TextEditingController ctl, String l) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: TextField(
                controller: ctl,
                obscureText: true,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: dec(l),
              ),
            );
        return AlertDialog(
          title: const Text('Tukar PIN'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            f(old, 'PIN semasa'),
            f(next, 'PIN baharu (6 digit)'),
            f(again, 'Ulang PIN baharu'),
            if (error != null) Text(error!, style: TextStyle(color: Theme.of(c).colorScheme.error)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
            FilledButton(
              onPressed: () async {
                if (next.text != again.text) {
                  set(() => error = 'PIN baharu tidak sama.');
                  return;
                }
                final err = await store.changePin(old.text, next.text);
                if (err != null) {
                  set(() => error = err);
                  return;
                }
                if (c.mounted) Navigator.pop(c);
                messenger.showSnackBar(const SnackBar(content: Text('PIN ditukar')));
              },
              child: const Text('Simpan'),
            ),
          ],
        );
      },
    ),
  );
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});
  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController name;
  late final Map<String, TextEditingController> co;
  late int payDay;
  String? stamp, signature;
  late bool stampOnPayslip, protectPayslips;
  late TimeOfDay start, end;
  late Set<int> weekend;
  bool _ready = false;

  static const _dayNames = ['Isn', 'Sel', 'Rab', 'Kha', 'Jum', 'Sab', 'Ahd'];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_ready) return;
    _ready = true;
    final s = StoreScope.of(context).settings;
    name = TextEditingController(text: s.name);
    co = {
      'regNo': TextEditingController(text: s.regNo),
      'address': TextEditingController(text: s.address),
      'phone': TextEditingController(text: s.phone),
      'email': TextEditingController(text: s.email),
      'epfNo': TextEditingController(text: s.epfNo),
      'socsoNo': TextEditingController(text: s.socsoNo),
      'taxNo': TextEditingController(text: s.taxNo),
    };
    payDay = s.payDay;
    stamp = s.stamp;
    signature = s.signature;
    stampOnPayslip = s.stampOnPayslip;
    protectPayslips = s.protectPayslips;
    co['signatoryName'] = TextEditingController(text: s.signatoryName);
    co['signatoryTitle'] = TextEditingController(text: s.signatoryTitle);
    final p = s.startTime.split(':');
    start = TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
    final q = s.endTime.split(':');
    end = TimeOfDay(hour: int.parse(q[0]), minute: int.parse(q[1]));
    weekend = {...s.weekendDays};
  }

  @override
  void dispose() {
    name.dispose();
    for (final x in co.values) {
      x.dispose();
    }
    super.dispose();
  }


  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.settings;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    Widget heading(String x) => Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
          child: Text(x, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Tetapan syarikat')),
      body: PageList(children: [
        TextField(controller: name, decoration: const InputDecoration(labelText: 'Nama syarikat')),
        heading('Maklumat pada slip gaji'),
        Text('Slip gaji yang lengkap lebih diyakini bank untuk permohonan pinjaman.',
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        TextField(controller: co['regNo'], decoration: const InputDecoration(labelText: 'No. pendaftaran SSM', hintText: '202301012345 (1501234-X)')),
        TextField(controller: co['address'], maxLines: 2, decoration: const InputDecoration(labelText: 'Alamat perniagaan')),
        Row(children: [
          Expanded(child: TextField(controller: co['phone'], keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Telefon'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: co['email'], keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Emel'))),
        ]),
        TextField(controller: co['epfNo'], decoration: const InputDecoration(labelText: 'No. majikan KWSP')),
        TextField(controller: co['socsoNo'], decoration: const InputDecoration(labelText: 'No. majikan PERKESO')),
        TextField(controller: co['taxNo'], decoration: const InputDecoration(labelText: 'No. majikan LHDN (No. E)')),
        DropdownButtonFormField<int>(
          initialValue: payDay,
          decoration: const InputDecoration(labelText: 'Tarikh gaji dibayar', helperText: 'Akta Kerja: selewat-lewatnya hari ke-7 selepas bulan gaji'),
          items: [
            const DropdownMenuItem(value: 0, child: Text('Hari terakhir bulan gaji')),
            for (var d = 1; d <= 7; d++) DropdownMenuItem(value: d, child: Text('$d haribulan bulan berikutnya')),
          ],
          onChanged: (v) => setState(() => payDay = v ?? 0),
        ),
        heading('Cop & tandatangan'),
        Text('Dicetak pada surat pengesahan majikan dan Borang EA. Guna gambar PNG berlatar telus atau JPG berlatar putih (maks. 300 KB).',
            style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        Row(children: [
          Expanded(child: _ImageSlot(label: 'Cop syarikat', value: stamp, onChanged: (v) => setState(() => stamp = v))),
          const SizedBox(width: 12),
          Expanded(child: _ImageSlot(label: 'Tandatangan', value: signature, onChanged: (v) => setState(() => signature = v))),
        ]),
        TextField(controller: co['signatoryName'], decoration: const InputDecoration(labelText: 'Nama penandatangan')),
        TextField(controller: co['signatoryTitle'], decoration: const InputDecoration(labelText: 'Jawatan penandatangan', hintText: 'Contoh: Pemilik / Pengurus')),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            SwitchListTile(
              value: stampOnPayslip,
              onChanged: (v) => setState(() => stampOnPayslip = v),
              title: const Text('Cop & tandatangan pada slip gaji'),
              subtitle: const Text('Sesetengah bank lebih yakin dengan slip yang dicop'),
            ),
            const Divider(),
            SwitchListTile(
              value: protectPayslips,
              onChanged: (v) => setState(() => protectPayslips = v),
              title: const Text('Kunci PDF slip gaji'),
              subtitle: const Text('Kata laluan: 6 digit terakhir No. KP pekerja (PDPA)'),
            ),
          ]),
        ),
        heading('Waktu kerja'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ListTile(
              title: const Text('Waktu mula kerja'),
              subtitle: const Text('Punch masuk selepas waktu ini ditanda lewat'),
              trailing: Text('${two(start.hour)}:${two(start.minute)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () async {
                final v = await showTimePicker(context: context, initialTime: start);
                if (v != null) setState(() => start = v);
              },
            ),
            const Divider(),
            ListTile(
              title: const Text('Waktu tamat kerja'),
              subtitle: const Text('Punch keluar sebelum waktu ini ditanda balik awal'),
              trailing: Text('${two(end.hour)}:${two(end.minute)}', style: const TextStyle(fontWeight: FontWeight.w700)),
              onTap: () async {
                final v = await showTimePicker(context: context, initialTime: end);
                if (v != null) setState(() => end = v);
              },
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Hari tutup', style: t.bodyLarge),
                Text('Tidak dikira sebagai hari bekerja untuk cuti dan kehadiran', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 10),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (var d = 1; d <= 7; d++)
                    FilterChip(
                      label: Text(_dayNames[d - 1]),
                      selected: weekend.contains(d),
                      onSelected: (v) => setState(() => v ? weekend.add(d) : weekend.remove(d)),
                    ),
                ]),
              ]),
            ),
          ]),
        ),
        heading('Operasi studio'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            ListTile(
              leading: const Icon(Icons.store_mall_directory_outlined),
              title: const Text('Cawangan'),
              subtitle: Text(s.branches.map((b) => b.name).join(' · ')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const BranchesScreen())),
            ),
            const Divider(indent: 56),
            ListTile(
              leading: const Icon(Icons.view_week_outlined),
              title: const Text('Syif kerja'),
              subtitle: Text('${s.shifts.length + 1} syif'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const ShiftsScreen())),
            ),
            const Divider(indent: 56),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Jenis job & kadar komisen'),
              subtitle: Text('${s.jobTypes.length} jenis'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const JobTypesScreen())),
            ),
            const Divider(indent: 56),
            ListTile(
              leading: const Icon(Icons.checklist_outlined),
              title: const Text('Wizard tetapan permulaan'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const SetupWizardScreen())),
            ),
          ]),
        ),
        heading('Cuti umum'),
        const _Holidays(),
        heading('Punch masuk'),
        Card(
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            leading: const Icon(Icons.where_to_vote_outlined),
            title: const Text('Tetapan punch'),
            subtitle: Text(s.hasOffice
                ? 'Radius ${s.radiusM.round()} m${s.requireSelfie ? ' · selfie wajib' : ''}'
                : 'Lokasi kedai belum ditetapkan'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const PunchSettingsScreen())),
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () async {
            final st = store.settings
              ..name = name.text.trim()
              ..regNo = co['regNo']!.text.trim()
              ..address = co['address']!.text.trim()
              ..phone = co['phone']!.text.trim()
              ..email = co['email']!.text.trim()
              ..epfNo = co['epfNo']!.text.trim()
              ..socsoNo = co['socsoNo']!.text.trim()
              ..taxNo = co['taxNo']!.text.trim()
              ..payDay = payDay
              ..stamp = stamp
              ..signature = signature
              ..signatoryName = co['signatoryName']!.text.trim()
              ..signatoryTitle = co['signatoryTitle']!.text.trim()
              ..stampOnPayslip = stampOnPayslip
              ..protectPayslips = protectPayslips
              ..startTime = '${two(start.hour)}:${two(start.minute)}'
              ..endTime = '${two(end.hour)}:${two(end.minute)}'
              ..weekendDays = (weekend.toList()..sort());
            final nav = Navigator.of(context);
            await store.updateSettings(st);
            nav.pop();
          },
          child: const Text('Simpan'),
        ),
      ]),
    );
  }
}

/// Public holidays: not counted as working days for leave or attendance.
class _Holidays extends StatelessWidget {
  const _Holidays();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.settings;
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final yr = '${store.now.year}';
    final list = s.holidays.where((d) => d.compareTo('$yr-01-01') >= 0).toList();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
            child: Text('Belum ada cuti umum. Tambah cuti kebangsaan dan cuti negeri Kelantan supaya kiraan cuti dan kehadiran tepat.',
                style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        for (final d in list)
          ListTile(
            dense: true,
            title: Text(s.holidayNames[d] ?? 'Cuti umum'),
            subtitle: Text(longDate(parseYmd(d))),
            trailing: IconButton(
              tooltip: 'Buang',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => store.removeHoliday(d),
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: OutlinedButton.icon(
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                initialDate: store.now,
                firstDate: DateTime(store.now.year - 1),
                lastDate: DateTime(store.now.year + 2, 12, 31),
                helpText: 'Tarikh cuti umum',
              );
              if (d == null || !context.mounted) return;
              final ctl = TextEditingController();
              final name = await showDialog<String>(
                context: context,
                builder: (c) => AlertDialog(
                  title: Text(longDate(d)),
                  content: TextField(
                    controller: ctl,
                    autofocus: true,
                    decoration: const InputDecoration(labelText: 'Nama cuti', hintText: 'Contoh: Hari Keputeraan Sultan Kelantan'),
                  ),
                  actions: [
                    TextButton(onPressed: () => Navigator.pop(c), child: const Text('Batal')),
                    FilledButton(onPressed: () => Navigator.pop(c, ctl.text.trim()), child: const Text('Tambah')),
                  ],
                ),
              );
              ctl.dispose();
              if (name == null) return;
              await store.addHoliday(ymd(d), name.isEmpty ? 'Cuti umum' : name);
            },
            icon: const Icon(Icons.add),
            label: const Text('Tambah cuti umum'),
          ),
        ),
      ]),
    );
  }
}

/// Picks a small PNG/JPEG and keeps it as base64.
class _ImageSlot extends StatelessWidget {
  const _ImageSlot({required this.label, required this.value, required this.onChanged});
  final String label;
  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () async {
          final messenger = ScaffoldMessenger.of(context);
          final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['png', 'jpg', 'jpeg']);
          if (files.isEmpty) return;
          final bytes = await files.single.readAsBytes();
          if (bytes.length > 300 * 1024) {
            messenger.showSnackBar(const SnackBar(content: Text('Gambar terlalu besar. Maksimum 300 KB.')));
            return;
          }
          onChanged(base64Encode(bytes));
        },
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(children: [
            SizedBox(
              height: 72,
              child: value == null
                  ? Icon(Icons.add_photo_alternate_outlined, size: 32, color: cs.onSurfaceVariant)
                  : Container(
                      color: Colors.white,
                      padding: const EdgeInsets.all(4),
                      child: RefImage(value!, fit: BoxFit.contain),
                    ),
            ),
            const SizedBox(height: 6),
            Text(label, style: t.labelMedium),
            if (value != null)
              TextButton(onPressed: () => onChanged(null), child: const Text('Buang'))
            else
              Text('Tekan untuk pilih', style: t.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ]),
        ),
      ),
    );
  }
}
