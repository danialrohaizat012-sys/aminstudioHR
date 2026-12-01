// "Muat turun semua data (Excel)": everything a manager can see, one sheet
// per kind of record, for the company's own records or an accountant.

import 'dart:typed_data';

import '../format.dart';
import '../models.dart';
import '../store.dart';
import 'xlsx.dart';

Future<Uint8List> exportWorkbook(HrStore store) async {
  // The app keeps only recent attendance in memory; fetch all of it.
  var attendance = store.attendance.values.toList();
  if (store.online) {
    final rows = await store.backend!.select('attendance');
    attendance = [for (final r in rows) AttendanceRecord.fromJson(Map<String, dynamic>.from(r['data'] as Map))];
  }
  attendance.sort((a, b) => a.date != b.date ? b.date.compareTo(a.date) : store.nameOf(a.empId).compareTo(store.nameOf(b.empId)));

  String branch(String? id) => store.settings.branchById(id).name;
  String status(ReqStatus s) => switch (s) {
        ReqStatus.pending => 'Menunggu',
        ReqStatus.approved => 'Lulus',
        ReqStatus.rejected => 'Tolak',
      };

  final employees = XlsxSheet('Pekerja', [
    'ID', 'Nama', 'No. pekerja', 'Jawatan', 'Jabatan', 'Cawangan', 'Tarikh mula', 'Hari terakhir', 'Status',
    'Gaji pokok', 'Elaun tetap', 'No. KP', 'Telefon', 'Emel', 'Alamat', 'Bank', 'No. akaun', 'No. KWSP', 'No. PERKESO',
    'No. cukai', 'Kategori PCB', 'Anak', 'Zakat sebulan', 'SKBBK', 'Cuti tahunan', 'Cuti sakit', 'Pengurus',
  ], [
    for (final e in [...store.employees]..sort((a, b) => a.name.compareTo(b.name)))
      [
        e.id, e.name, e.staffNo, e.position, e.dept, branch(e.branchId), ymd(e.joinDate), e.lastDay ?? '',
        e.active ? 'Aktif' : 'Berhenti', e.salary, e.allowance, e.ic, e.phone, e.email, e.address, e.bank, e.bankAcc, e.epfNo,
        e.socsoNo, e.taxNo, e.taxCategory, e.children, e.zakat, e.skbbk ? 'Ya' : 'Tidak', e.leaveAnnual,
        e.leaveMedical, e.isAdmin ? 'Ya' : 'Tidak',
      ],
  ]);

  final att = XlsxSheet('Kehadiran', [
    'Tarikh', 'Nama', 'Masuk', 'Keluar', 'Lewat (minit)', 'Jam bekerja', 'Rehat (minit)', 'Cawangan punch',
    'Jarak masuk (m)', 'Sebab luar kawasan', 'Dibetulkan oleh',
  ], [
    for (final a in attendance)
      [
        a.date, store.nameOf(a.empId), a.clockIn, a.clockOut, store.lateMinutes(a),
        double.parse((store.workedMinutes(a) / 60).toStringAsFixed(2)),
        a.breaks.fold<int>(0, (s, b) => s + store.breakMinutes(b, until: a.clockOut)),
        a.inMark?.branchId == null ? '' : branch(a.inMark!.branchId), a.inMark?.distance?.round(),
        [a.inMark?.note, a.outMark?.note].whereType<String>().where((n) => n.isNotEmpty).join(' / '), a.editedBy ?? '',
      ],
  ]);

  final req = XlsxSheet('Permohonan', [
    'Dihantar', 'Nama', 'Jenis', 'Status', 'Jenis cuti / kategori', 'Dari / tarikh', 'Hingga', 'Hari', 'Jam OT',
    'Kadar OT', 'Jumlah (RM)', 'Nota', 'Keputusan', 'Diputuskan', 'Dibayar dalam gaji',
  ], [
    for (final r in [...store.requests]..sort((a, b) => b.createdAt.compareTo(a.createdAt)))
      [
        ymd(r.createdAt), store.nameOf(r.empId), r.kind.label, status(r.status), r.leaveType ?? r.category ?? '',
        r.from ?? r.date ?? '', r.to ?? '', r.kind == ReqKind.leave ? r.days : null,
        r.kind == ReqKind.overtime ? r.hours : null, r.kind == ReqKind.overtime ? r.rate : null,
        r.kind == ReqKind.claim ? r.amount : null, r.note, r.decisionNote,
        r.decidedAt == null ? '' : ymd(r.decidedAt!), r.status == ReqStatus.approved ? store.payMonthOf(r) : '',
      ],
  ]);

  final pay = XlsxSheet('Gaji', [
    'Bulan', 'Nama', 'No. KP', 'Cawangan', 'Gaji pokok', 'Elaun', 'OT', 'Komisen', 'Komisen job', 'Bonus',
    'Elaun tambahan', 'Cuti tanpa gaji', 'Kasar', 'KWSP pekerja', 'KWSP majikan', 'PERKESO pekerja',
    'PERKESO majikan', 'SKBBK', 'SIP pekerja', 'SIP majikan', 'PCB', 'Zakat', 'Potongan lain', 'Tuntutan', 'Bersih',
  ], [
    for (final run in [...store.payruns]..sort((a, b) => b.month.compareTo(a.month)))
      for (final l in run.lines)
        [
          run.month, l.name, l.ic, l.branch, l.basic, l.allowance, l.overtime, l.commission, l.jobCommission, l.bonus,
          l.extraAllowance, l.unpaidLeave, l.gross, l.epfEe, l.epfEr, l.socsoEe, l.socsoEr, l.skbbkEe, l.eisEe,
          l.eisEr, l.pcb, l.zakat, l.otherDeduction, l.claims, l.net,
        ],
  ]);

  final jobs = XlsxSheet('Job', ['Tarikh', 'Job', 'Jenis', 'Cawangan', 'Staf', 'Komisen (RM)', 'Nota'], [
    for (final j in [...store.jobs]..sort((a, b) => b.date.compareTo(a.date)))
      for (final s in j.staff.entries)
        [j.date, j.title, store.jobType(j.typeId)?.name ?? '', branch(j.branchId), store.nameOf(s.key), s.value, j.note],
  ]);

  final roster = XlsxSheet('Roster', ['Tarikh', 'Nama', 'Syif'], [
    for (final e in (store.roster.entries.toList()..sort((a, b) => b.key.compareTo(a.key))))
      [
        e.key.substring(e.key.lastIndexOf('_') + 1),
        store.nameOf(e.key.substring(0, e.key.lastIndexOf('_'))),
        e.value == 'off' ? 'Off' : store.settings.allShifts.where((s) => s.id == e.value).firstOrNull?.label ?? e.value,
      ],
  ]);

  return buildXlsx([employees, att, req, pay, jobs, roster]);
}
