// Data model for Amin Studio HR.
//
// Every record serialises to plain JSON so the local store can persist it,
// and so a remote backend (Supabase, Firebase, REST) can replace it later
// without touching the screens.

enum ReqStatus { pending, approved, rejected }

extension ReqStatusLabel on ReqStatus {
  String get label => switch (this) {
        ReqStatus.pending => 'Menunggu',
        ReqStatus.approved => 'Diluluskan',
        ReqStatus.rejected => 'Ditolak',
      };
}

enum ReqKind { leave, claim, overtime }

extension ReqKindLabel on ReqKind {
  String get label => switch (this) {
        ReqKind.leave => 'Cuti',
        ReqKind.claim => 'Tuntutan',
        ReqKind.overtime => 'Lebih masa',
      };
}

const leaveTypes = <String>[
  'Cuti Tahunan',
  'Cuti Sakit',
  'Cuti Kecemasan',
  'Cuti Tanpa Gaji',
  'Cuti Bersalin',
  'Cuti Paterniti',
];

/// Leave that needs a medical certificate (MC) attached.
const mcLeaveTypes = {'Cuti Sakit'};

/// Whether an attachment (base64 or `sb:` storage ref) is a PDF rather than
/// a photo.
bool isPdfAttachment(String ref) => ref.startsWith('JVBER') || ref.toLowerCase().endsWith('.pdf');

const claimCategories = <String>[
  'Perjalanan / Minyak',
  'Tol & Parkir',
  'Makan',
  'Perubatan',
  'Telefon',
  'Penginapan',
  'Lain-lain',
];

class Employee {
  Employee({
    required this.id,
    required this.name,
    this.position = '',
    this.dept = '',
    this.email = '',
    this.phone = '',
    this.ic = '',
    this.bank = '',
    this.bankAcc = '',
    required this.joinDate,
    this.salary = 0,
    this.allowance = 0,
    this.leaveAnnual = 8,
    this.leaveMedical = 14,
    this.isAdmin = false,
    this.active = true,
    this.pinHash,
    this.pinSalt,
    this.probationEnd,
    this.contractEnd,
    this.consentAt,
    this.photo,
    this.staffNo = '',
    this.epfNo = '',
    this.socsoNo = '',
    this.taxNo = '',
    this.taxCategory = 1,
    this.children = 0,
    this.zakat = 0,
    this.skbbk = true,
    this.branchId = '',
    this.lastDay,
    this.openingYear = 0,
    this.openingGross = 0,
    this.openingEpf = 0,
    this.openingPcb = 0,
    this.openingZakat = 0,
    this.address = '',
  });

  /// Home address.
  String address;

  /// The branch this employee works at ('' = the main branch).
  String branchId;

  /// Last day of work (yyyy-mm-dd) for someone who has left; their final
  /// month is paid up to this day.
  String? lastDay;

  /// Pay already received this year before payroll moved to this system
  /// (from the old payroll or a previous employer). PCB needs it.
  int openingYear;
  double openingGross, openingEpf, openingPcb, openingZakat;

  final String id;
  // Statutory references printed on the payslip.
  String staffNo, epfNo, socsoNo, taxNo;

  /// LHDN MTD category: 1 single, 2 married with a non-working spouse,
  /// 3 married with a working spouse / divorced / widowed.
  int taxCategory;
  int children; // qualifying child relief units for MTD
  double zakat; // monthly zakat deducted through payroll (reduces PCB)
  bool skbbk; // PERKESO LINDUNG 24 Jam (non-occupational accident) contribution
  String name, position, dept, email, phone, ic, bank, bankAcc;
  DateTime joinDate;
  double salary, allowance;
  int leaveAnnual, leaveMedical;
  bool isAdmin, active;
  String? pinHash, pinSalt; // salted SHA-256 of the sign-in PIN, never the PIN itself
  String? probationEnd, contractEnd; // yyyy-mm-dd
  String? consentAt; // when the employee accepted the GPS/selfie privacy notice (PDPA)
  String? photo; // profile picture, base64 JPEG

  /// Date of birth from a Malaysian IC (YYMMDD-PB-###G), or null.
  DateTime? get birthDate {
    final m = RegExp(r'^(\d{2})(\d{2})(\d{2})').firstMatch(ic.replaceAll('-', ''));
    if (m == null) return null;
    final yy = int.parse(m[1]!), mm = int.parse(m[2]!), dd = int.parse(m[3]!);
    if (mm < 1 || mm > 12 || dd < 1 || dd > 31) return null;
    final century = yy > (DateTime.now().year % 100) ? 1900 : 2000;
    return DateTime(century + yy, mm, dd);
  }

  String get firstName => name.split(' ').first;
  String get initials => name
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .take(2)
      .map((w) => w[0].toUpperCase())
      .join();

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'position': position,
        'dept': dept,
        'email': email,
        'phone': phone,
        'ic': ic,
        'bank': bank,
        'bankAcc': bankAcc,
        'joinDate': joinDate.toIso8601String(),
        'salary': salary,
        'allowance': allowance,
        'leaveAnnual': leaveAnnual,
        'leaveMedical': leaveMedical,
        'isAdmin': isAdmin,
        'active': active,
        'pinHash': pinHash,
        'pinSalt': pinSalt,
        'probationEnd': probationEnd,
        'contractEnd': contractEnd,
        'consentAt': consentAt,
        'photo': photo,
        'staffNo': staffNo,
        'epfNo': epfNo,
        'socsoNo': socsoNo,
        'taxNo': taxNo,
        'taxCategory': taxCategory,
        'children': children,
        'zakat': zakat,
        'skbbk': skbbk,
        'branchId': branchId,
        'lastDay': lastDay,
        'openingYear': openingYear,
        'openingGross': openingGross,
        'openingEpf': openingEpf,
        'openingPcb': openingPcb,
        'openingZakat': openingZakat,
        'address': address,
      };

  factory Employee.fromJson(Map<String, dynamic> j) => Employee(
        id: j['id'],
        name: j['name'] ?? '',
        position: j['position'] ?? '',
        dept: j['dept'] ?? '',
        email: j['email'] ?? '',
        phone: j['phone'] ?? '',
        ic: j['ic'] ?? '',
        bank: j['bank'] ?? '',
        bankAcc: j['bankAcc'] ?? '',
        joinDate: DateTime.parse(j['joinDate']),
        salary: (j['salary'] ?? 0).toDouble(),
        allowance: (j['allowance'] ?? 0).toDouble(),
        leaveAnnual: j['leaveAnnual'] ?? 8,
        leaveMedical: j['leaveMedical'] ?? 14,
        isAdmin: j['isAdmin'] ?? false,
        active: j['active'] ?? true,
        pinHash: j['pinHash'],
        pinSalt: j['pinSalt'],
        probationEnd: j['probationEnd'],
        contractEnd: j['contractEnd'],
        consentAt: j['consentAt'],
        photo: j['photo'],
        staffNo: j['staffNo'] ?? '',
        epfNo: j['epfNo'] ?? '',
        socsoNo: j['socsoNo'] ?? '',
        taxNo: j['taxNo'] ?? '',
        taxCategory: j['taxCategory'] ?? 1,
        children: j['children'] ?? 0,
        zakat: (j['zakat'] ?? 0).toDouble(),
        skbbk: j['skbbk'] ?? true,
        branchId: j['branchId'] ?? '',
        lastDay: j['lastDay'],
        openingYear: j['openingYear'] ?? 0,
        openingGross: (j['openingGross'] ?? 0).toDouble(),
        openingEpf: (j['openingEpf'] ?? 0).toDouble(),
        openingPcb: (j['openingPcb'] ?? 0).toDouble(),
        openingZakat: (j['openingZakat'] ?? 0).toDouble(),
        address: j['address'] ?? '',
      );
}

/// One request type for leave, claims and overtime, so approvals, history
/// and notifications are handled by the same code.
class HrRequest {
  HrRequest({
    required this.id,
    required this.kind,
    required this.empId,
    required this.createdAt,
    this.status = ReqStatus.pending,
    this.decidedAt,
    this.leaveType,
    this.from,
    this.to,
    this.days = 0,
    this.halfDay,
    this.category,
    this.amount = 0,
    this.date,
    this.hours = 0,
    this.rate = 1.5,
    this.note = '',
    this.receipt,
    this.decisionNote = '',
    this.payMonth,
  });

  /// Month (yyyy-mm) the pay effect of an approved claim, overtime or unpaid
  /// leave goes into. Normally the month of the request's date; when that
  /// month's payroll was already finalised at approval, the next open month.
  String? payMonth;

  final String id;
  final ReqKind kind;
  final String empId;
  final DateTime createdAt;
  ReqStatus status;
  DateTime? decidedAt;

  // leave
  String? leaveType;
  String? from, to; // yyyy-mm-dd
  double days;
  String? halfDay; // 'am' | 'pm'
  // claim
  String? category;
  double amount;
  // claim + overtime
  String? date; // yyyy-mm-dd
  // overtime
  double hours, rate;

  String note;
  String? receipt; // claim receipt or leave MC: base64 JPEG/PDF, or an `sb:` storage ref once uploaded
  String decisionNote; // manager's reason, mainly when rejecting

  Map<String, dynamic> toJson() => {
        'id': id,
        'kind': kind.name,
        'receipt': receipt,
        'decisionNote': decisionNote,
        'payMonth': payMonth,
        'empId': empId,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'decidedAt': decidedAt?.toIso8601String(),
        'leaveType': leaveType,
        'from': from,
        'to': to,
        'days': days,
        'halfDay': halfDay,
        'category': category,
        'amount': amount,
        'date': date,
        'hours': hours,
        'rate': rate,
        'note': note,
      };

  factory HrRequest.fromJson(Map<String, dynamic> j) => HrRequest(
        id: j['id'],
        kind: ReqKind.values.byName(j['kind']),
        empId: j['empId'],
        createdAt: DateTime.parse(j['createdAt']),
        status: ReqStatus.values.byName(j['status']),
        decidedAt:
            j['decidedAt'] == null ? null : DateTime.parse(j['decidedAt']),
        leaveType: j['leaveType'],
        from: j['from'],
        to: j['to'],
        days: (j['days'] ?? 0).toDouble(),
        halfDay: j['halfDay'],
        category: j['category'],
        amount: (j['amount'] ?? 0).toDouble(),
        date: j['date'],
        hours: (j['hours'] ?? 0).toDouble(),
        rate: (j['rate'] ?? 1.5).toDouble(),
        payMonth: j['payMonth'],
        note: j['note'] ?? '',
        receipt: j['receipt'],
        decisionNote: j['decisionNote'] ?? '',
      );
}

/// One side of a punch: where and how it was made.
class PunchMark {
  PunchMark({
    required this.time,
    this.lat,
    this.lng,
    this.accuracy,
    this.distance,
    this.photo,
    this.note = '',
    this.mocked = false,
    this.address,
    this.device,
    this.branchId,
  });

  final String? branchId; // nearest branch when the punch was made
  final String time; // HH:mm
  final double? lat, lng, accuracy; // accuracy in metres
  final double? distance; // metres from the office, when both are known
  String? photo; // selfie: base64 JPEG, or a stored file reference (sb:...)
  final String note; // reason given when punching outside the area
  final bool mocked; // the device reported a mock (fake GPS) location
  final String? address; // street address looked up from lat/lng, when available
  final String? device; // phone model or browser used for the punch

  /// Google Maps link for the punch location.
  String? get mapUrl => hasLocation ? 'https://www.google.com/maps/search/?api=1&query=$lat,$lng' : null;

  bool get hasLocation => lat != null && lng != null;

  Map<String, dynamic> toJson() => {
        'time': time,
        'lat': lat,
        'lng': lng,
        'accuracy': accuracy,
        'distance': distance,
        'photo': photo,
        'note': note,
        'mocked': mocked,
        'address': address,
        'device': device,
        'branchId': branchId,
      };

  factory PunchMark.fromJson(Map<String, dynamic> j) => PunchMark(
        time: j['time'],
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        accuracy: (j['accuracy'] as num?)?.toDouble(),
        distance: (j['distance'] as num?)?.toDouble(),
        photo: j['photo'],
        note: j['note'] ?? '',
        mocked: j['mocked'] ?? false,
        address: j['address'],
        device: j['device'],
        branchId: j['branchId'],
      );
}

/// A break during the working day (meal, prayers).
class BreakSession {
  BreakSession({required this.label, required this.start, this.end});
  final String label;
  final String start; // HH:mm
  String? end; // null while the break is still running

  Map<String, dynamic> toJson() => {'label': label, 'start': start, 'end': end};
  factory BreakSession.fromJson(Map<String, dynamic> j) =>
      BreakSession(label: j['label'] ?? 'Rehat', start: j['start'], end: j['end']);
}

const breakLabels = ['Rehat makan', 'Solat', 'Rehat makan & solat', 'Rehat lain'];

class AttendanceRecord {
  AttendanceRecord({
    required this.empId,
    required this.date,
    this.clockIn,
    this.clockOut,
    this.inMark,
    this.outMark,
    this.editedBy,
    List<BreakSession>? breaks,
  }) : breaks = breaks ?? [];

  final String empId;
  final String date; // yyyy-mm-dd
  String? clockIn, clockOut; // HH:mm
  PunchMark? inMark, outMark; // null for records entered by HR
  String? editedBy; // set when HR corrected the times
  final List<BreakSession> breaks;

  BreakSession? get openBreak => breaks.where((b) => b.end == null).firstOrNull;

  String get key => '${empId}_$date';

  Map<String, dynamic> toJson() => {
        'empId': empId,
        'date': date,
        'in': clockIn,
        'out': clockOut,
        'inMark': inMark?.toJson(),
        'outMark': outMark?.toJson(),
        'editedBy': editedBy,
        'breaks': breaks.map((b) => b.toJson()).toList(),
      };

  factory AttendanceRecord.fromJson(Map<String, dynamic> j) => AttendanceRecord(
        empId: j['empId'],
        date: j['date'],
        clockIn: j['in'],
        clockOut: j['out'],
        inMark: j['inMark'] == null ? null : PunchMark.fromJson(Map<String, dynamic>.from(j['inMark'])),
        outMark: j['outMark'] == null ? null : PunchMark.fromJson(Map<String, dynamic>.from(j['outMark'])),
        editedBy: j['editedBy'],
        breaks: (j['breaks'] as List? ?? [])
            .map((b) => BreakSession.fromJson(Map<String, dynamic>.from(b)))
            .toList(),
      );
}

class Announcement {
  Announcement({
    required this.id,
    required this.title,
    required this.body,
    required this.createdAt,
    this.pinned = false,
    this.branchId,
  });

  final String id;
  String title, body;
  final DateTime createdAt;
  bool pinned;
  String? branchId; // null = everyone

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'createdAt': createdAt.toIso8601String(),
        'pinned': pinned,
        'branchId': branchId,
      };

  factory Announcement.fromJson(Map<String, dynamic> j) => Announcement(
        id: j['id'],
        title: j['title'],
        body: j['body'],
        createdAt: DateTime.parse(j['createdAt']),
        pinned: j['pinned'] ?? false,
        branchId: j['branchId'],
      );
}

/// One employee's computed pay for one month. Stored as a snapshot when the
/// month is finalised, so later salary edits never change an issued slip.
class PayLine {
  PayLine({
    required this.empId,
    required this.name,
    required this.position,
    required this.ic,
    required this.bank,
    required this.bankAcc,
    required this.basic,
    required this.allowance,
    required this.overtime,
    required this.unpaidLeave,
    required this.gross,
    required this.epfEe,
    required this.epfEr,
    required this.socsoEe,
    required this.socsoEr,
    required this.eisEe,
    required this.eisEr,
    required this.pcb,
    required this.claims,
    required this.net,
    this.bonus = 0,
    this.commission = 0,
    this.extraAllowance = 0,
    this.otherDeduction = 0,
    this.adjustNote = '',
    this.jobCommission = 0,
    this.jobCount = 0,
    this.skbbkEe = 0,
    this.zakat = 0,
    this.staffNo = '',
    this.dept = '',
    this.epfNo = '',
    this.socsoNo = '',
    this.taxNo = '',
    this.joinDate = '',
    this.unpaidDays = 0,
    this.otHours = 0,
    this.annualEnt = 0,
    this.annualUsed = 0,
    this.sickEnt = 0,
    this.sickUsed = 0,
    this.otItems = const [],
    this.branch = '',
    this.daysPaid = 0,
    this.monthDays = 0,
  });

  /// For a month worked only in part (joined or left mid-month): calendar
  /// days paid out of the days in the month. Both 0 for a full month.
  final int daysPaid, monthDays;
  bool get prorated => monthDays > 0 && daysPaid < monthDays;

  /// Branch name when the line was computed ('' for a single-branch company).
  final String branch;

  /// Leave entitlement and days taken this year up to the end of the month.
  final double annualEnt, annualUsed, sickEnt, sickUsed;

  /// Overtime by rate: (rate, hours, amount).
  final List<(double, double, double)> otItems;

  /// Ordinary rate of pay (Employment Act): monthly basic / 26, and / 8.
  double get orpDaily => basic / 26;
  double get orpHourly => basic / 26 / 8;

  final String empId, name, position, ic, bank, bankAcc;
  final double skbbkEe; // PERKESO LINDUNG 24 Jam, employee only
  final double zakat;
  // Snapshot of the employee's details when the month was finalised, so an
  // old payslip still shows what was true then.
  final String staffNo, dept, epfNo, socsoNo, taxNo, joinDate;
  final double unpaidDays, otHours;
  final double basic, allowance, overtime, unpaidLeave, gross;
  final double epfEe, epfEr, socsoEe, socsoEr, eisEe, eisEr, pcb;
  final double claims, net;
  final double bonus, commission, extraAllowance; // one-off earnings this month
  final double otherDeduction; // e.g. salary advance repayment
  final String adjustNote;
  final double jobCommission; // from jobs recorded this month
  final int jobCount;

  double get deductions => epfEe + socsoEe + skbbkEe + eisEe + pcb + zakat + otherDeduction;
  double get employerCost => gross + epfEr + socsoEr + eisEr + claims;

  Map<String, dynamic> toJson() => {
        'empId': empId,
        'name': name,
        'position': position,
        'ic': ic,
        'bank': bank,
        'bankAcc': bankAcc,
        'basic': basic,
        'allowance': allowance,
        'overtime': overtime,
        'unpaidLeave': unpaidLeave,
        'gross': gross,
        'epfEe': epfEe,
        'epfEr': epfEr,
        'socsoEe': socsoEe,
        'socsoEr': socsoEr,
        'eisEe': eisEe,
        'eisEr': eisEr,
        'pcb': pcb,
        'claims': claims,
        'net': net,
        'bonus': bonus,
        'commission': commission,
        'extraAllowance': extraAllowance,
        'otherDeduction': otherDeduction,
        'adjustNote': adjustNote,
        'jobCommission': jobCommission,
        'jobCount': jobCount,
        'skbbkEe': skbbkEe,
        'zakat': zakat,
        'staffNo': staffNo,
        'dept': dept,
        'epfNo': epfNo,
        'socsoNo': socsoNo,
        'taxNo': taxNo,
        'joinDate': joinDate,
        'unpaidDays': unpaidDays,
        'otHours': otHours,
        'annualEnt': annualEnt,
        'annualUsed': annualUsed,
        'sickEnt': sickEnt,
        'sickUsed': sickUsed,
        'otItems': [for (final (r, h, a) in otItems) {'rate': r, 'hours': h, 'amount': a}],
        'branch': branch,
        'daysPaid': daysPaid,
        'monthDays': monthDays,
      };

  factory PayLine.fromJson(Map<String, dynamic> j) {
    double d(String k) => (j[k] ?? 0).toDouble();
    return PayLine(
      empId: j['empId'],
      name: j['name'],
      position: j['position'] ?? '',
      ic: j['ic'] ?? '',
      bank: j['bank'] ?? '',
      bankAcc: j['bankAcc'] ?? '',
      basic: d('basic'),
      allowance: d('allowance'),
      overtime: d('overtime'),
      unpaidLeave: d('unpaidLeave'),
      gross: d('gross'),
      epfEe: d('epfEe'),
      epfEr: d('epfEr'),
      socsoEe: d('socsoEe'),
      socsoEr: d('socsoEr'),
      eisEe: d('eisEe'),
      eisEr: d('eisEr'),
      pcb: d('pcb'),
      claims: d('claims'),
      net: d('net'),
      bonus: d('bonus'),
      commission: d('commission'),
      extraAllowance: d('extraAllowance'),
      otherDeduction: d('otherDeduction'),
      adjustNote: j['adjustNote'] ?? '',
      jobCommission: d('jobCommission'),
      jobCount: (j['jobCount'] ?? 0) as int,
      skbbkEe: d('skbbkEe'),
      zakat: d('zakat'),
      staffNo: j['staffNo'] ?? '',
      dept: j['dept'] ?? '',
      epfNo: j['epfNo'] ?? '',
      socsoNo: j['socsoNo'] ?? '',
      taxNo: j['taxNo'] ?? '',
      joinDate: j['joinDate'] ?? '',
      unpaidDays: d('unpaidDays'),
      otHours: d('otHours'),
      annualEnt: d('annualEnt'),
      annualUsed: d('annualUsed'),
      sickEnt: d('sickEnt'),
      sickUsed: d('sickUsed'),
      branch: j['branch'] ?? '',
      daysPaid: (j['daysPaid'] ?? 0) as int,
      monthDays: (j['monthDays'] ?? 0) as int,
      otItems: [
        for (final x in (j['otItems'] as List? ?? const []))
          ((x['rate'] as num).toDouble(), (x['hours'] as num).toDouble(), (x['amount'] as num).toDouble()),
      ],
    );
  }
}

class PayRun {
  PayRun({required this.month, required this.createdAt, required this.lines});

  final String month; // yyyy-mm
  final DateTime createdAt;
  final List<PayLine> lines;

  double get totalNet => lines.fold(0, (s, l) => s + l.net);
  double get totalGross => lines.fold(0, (s, l) => s + l.gross);

  Map<String, dynamic> toJson() => {
        'month': month,
        'createdAt': createdAt.toIso8601String(),
        'lines': lines.map((l) => l.toJson()).toList(),
      };

  factory PayRun.fromJson(Map<String, dynamic> j) => PayRun(
        month: j['month'],
        createdAt: DateTime.parse(j['createdAt']),
        lines: (j['lines'] as List)
            .map((e) => PayLine.fromJson(Map<String, dynamic>.from(e)))
            .toList(),
      );
}

/// One shop location of the company. Staff belong to one branch; each branch
/// has its own punch area.
class Branch {
  Branch({required this.id, required this.name, this.address = '', this.lat, this.lng, this.radiusM = 150, this.minStaff = 1});

  final String id;
  String name, address;
  double? lat, lng;
  double radiusM;

  /// Fewest staff who must be working on an open day; the team calendar warns
  /// when leave would leave fewer.
  int minStaff;

  bool get hasLocation => lat != null && lng != null;

  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'address': address, 'lat': lat, 'lng': lng, 'radiusM': radiusM, 'minStaff': minStaff};

  factory Branch.fromJson(Map<String, dynamic> j) => Branch(
        id: j['id'],
        name: j['name'] ?? '',
        address: j['address'] ?? '',
        lat: (j['lat'] as num?)?.toDouble(),
        lng: (j['lng'] as num?)?.toDouble(),
        radiusM: (j['radiusM'] as num?)?.toDouble() ?? 150,
        minStaff: j['minStaff'] ?? 1,
      );
}

class CompanySettings {
  CompanySettings({
    this.name = 'Amin Photo Studio',
    this.startTime = '09:00',
    this.endTime = '18:00',
    List<int>? weekendDays,
    Map<String, String>? holidayNames,
    List<String>? holidays,
    List<Branch>? branches,
    this.requireLocation = true,
    this.requireSelfie = true,
    List<Shift>? shifts,
    List<JobType>? jobTypes,
    this.setupDone = true,
    this.regNo = '',
    this.address = '',
    this.phone = '',
    this.email = '',
    this.epfNo = '',
    this.socsoNo = '',
    this.taxNo = '',
    this.payDay = 0,
    this.stamp,
    this.signature,
    this.signatoryName = '',
    this.signatoryTitle = '',
    this.stampOnPayslip = false,
    this.protectPayslips = true,
  })  : branches = branches == null || branches.isEmpty ? [Branch(id: 'b1', name: 'Cawangan Utama')] : branches,
        shifts = shifts ?? [],
        jobTypes = jobTypes ?? defaultJobTypes(),
        holidays = holidays ?? [],
        holidayNames = holidayNames ?? {},
        weekendDays = weekendDays ?? [DateTime.friday];

  String name;
  // Printed on payslips: SSM registration, address and employer numbers.
  String regNo, address, phone, email, epfNo, socsoNo, taxNo;
  int payDay; // day of the month salary is paid; 0 = last day of the month
  String? stamp, signature; // company stamp and signatory's signature, base64 PNG/JPEG
  String signatoryName, signatoryTitle; // who signs letters and payslips
  bool stampOnPayslip; // print stamp + signature on payslips too (letters always)
  bool protectPayslips; // payslip PDFs open with the last 6 digits of the IC
  String startTime; // HH:mm, punch after this is late
  String endTime; // HH:mm, punch out before this is an early leave
  List<int> weekendDays; // DateTime.monday (1) .. DateTime.sunday (7); the shop closes on Friday
  List<String> holidays; // yyyy-mm-dd
  Map<String, String> holidayNames; // yyyy-mm-dd -> name

  // Punch rules. The area check only applies once HR has set the office
  // location (Profil > Tetapan syarikat > Guna lokasi semasa).
  /// Shop branches; never empty. The first one is the main branch.
  List<Branch> branches;

  bool get multiBranch => branches.length > 1;
  Branch branchById(String? id) => branches.firstWhere((b) => b.id == id, orElse: () => branches.first);

  // The main branch's location, kept for screens that predate branches.
  double? get officeLat => branches.first.lat;
  set officeLat(double? v) => branches.first.lat = v;
  double? get officeLng => branches.first.lng;
  set officeLng(double? v) => branches.first.lng = v;
  double get radiusM => branches.first.radiusM;
  set radiusM(double v) => branches.first.radiusM = v;
  bool requireLocation; // outside the radius needs a reason and is flagged
  bool requireSelfie; // photo proof on every punch (on by default)

  /// At least one branch has its punch location set.
  bool get hasOffice => branches.any((b) => b.hasLocation);

  /// Extra shifts besides the normal day (startTime–endTime).
  List<Shift> shifts;
  List<JobType> jobTypes;
  bool setupDone; // false until the first-time setup wizard is finished

  Shift get defaultShift => Shift(id: 'biasa', name: 'Biasa', start: startTime, end: endTime);
  List<Shift> get allShifts => [defaultShift, ...shifts];

  Map<String, dynamic> toJson() => {
        'name': name,
        'startTime': startTime,
        'endTime': endTime,
        'weekendDays': weekendDays,
        'holidays': holidays,
        'holidayNames': holidayNames,
        'branches': branches.map((b) => b.toJson()).toList(),
        'requireLocation': requireLocation,
        'requireSelfie': requireSelfie,
        'shifts': shifts.map((x) => x.toJson()).toList(),
        'jobTypes': jobTypes.map((x) => x.toJson()).toList(),
        'setupDone': setupDone,
        'regNo': regNo,
        'address': address,
        'phone': phone,
        'email': email,
        'epfNo': epfNo,
        'socsoNo': socsoNo,
        'taxNo': taxNo,
        'payDay': payDay,
        'stamp': stamp,
        'signature': signature,
        'signatoryName': signatoryName,
        'signatoryTitle': signatoryTitle,
        'stampOnPayslip': stampOnPayslip,
        'protectPayslips': protectPayslips,
      };

  factory CompanySettings.fromJson(Map<String, dynamic> j) => CompanySettings(
        name: j['name'] ?? '',
        startTime: j['startTime'] ?? '09:00',
        endTime: j['endTime'] ?? '18:00',
        weekendDays: j['weekendDays'] != null
            ? List<int>.from(j['weekendDays'])
            : j['weekendFriSat'] == true
                ? [DateTime.friday, DateTime.saturday]
                : j['weekendFriSat'] == false
                    ? [DateTime.saturday, DateTime.sunday]
                    : null,
        holidays: List<String>.from(j['holidays'] ?? const []),
        holidayNames: Map<String, String>.from(j['holidayNames'] ?? const {}),
        // Data saved before branches existed: the old office is the main branch.
        branches: j['branches'] != null
            ? (j['branches'] as List).map((x) => Branch.fromJson(Map<String, dynamic>.from(x))).toList()
            : [
                Branch(
                  id: 'b1',
                  name: 'Cawangan Utama',
                  lat: (j['officeLat'] as num?)?.toDouble(),
                  lng: (j['officeLng'] as num?)?.toDouble(),
                  radiusM: (j['radiusM'] as num?)?.toDouble() ?? 150,
                ),
              ],
        requireLocation: j['requireLocation'] ?? true,
        requireSelfie: j['requireSelfie'] ?? true,
        shifts: (j['shifts'] as List? ?? []).map((x) => Shift.fromJson(Map<String, dynamic>.from(x))).toList(),
        jobTypes: j['jobTypes'] == null
            ? null
            : (j['jobTypes'] as List).map((x) => JobType.fromJson(Map<String, dynamic>.from(x))).toList(),
        setupDone: j['setupDone'] ?? true,
        regNo: j['regNo'] ?? '',
        address: j['address'] ?? '',
        phone: j['phone'] ?? '',
        email: j['email'] ?? '',
        epfNo: j['epfNo'] ?? '',
        socsoNo: j['socsoNo'] ?? '',
        taxNo: j['taxNo'] ?? '',
        payDay: j['payDay'] ?? 0,
        stamp: j['stamp'],
        signature: j['signature'],
        signatoryName: j['signatoryName'] ?? '',
        signatoryTitle: j['signatoryTitle'] ?? '',
        stampOnPayslip: j['stampOnPayslip'] ?? false,
        protectPayslips: j['protectPayslips'] ?? true,
      );
}

/// Who did what and when. Written for every manager action.
class AuditEntry {
  AuditEntry({required this.at, required this.by, required this.action, this.detail = ''});

  final DateTime at;
  final String by; // display name of the signed-in user
  final String action;
  final String detail;

  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'by': by, 'action': action, 'detail': detail};

  factory AuditEntry.fromJson(Map<String, dynamic> j) =>
      AuditEntry(at: DateTime.parse(j['at']), by: j['by'] ?? '', action: j['action'] ?? '', detail: j['detail'] ?? '');
}

/// One-off pay items for one employee in one month, entered by HR before
/// the month is finalised.
class PayAdjustment {
  PayAdjustment({this.bonus = 0, this.commission = 0, this.extraAllowance = 0, this.otherDeduction = 0, this.note = ''});
  double bonus, commission, extraAllowance, otherDeduction;
  String note;

  bool get isEmpty => bonus == 0 && commission == 0 && extraAllowance == 0 && otherDeduction == 0;

  Map<String, dynamic> toJson() => {
        'bonus': bonus,
        'commission': commission,
        'extraAllowance': extraAllowance,
        'otherDeduction': otherDeduction,
        'note': note,
      };

  factory PayAdjustment.fromJson(Map<String, dynamic> j) => PayAdjustment(
        bonus: (j['bonus'] ?? 0).toDouble(),
        commission: (j['commission'] ?? 0).toDouble(),
        extraAllowance: (j['extraAllowance'] ?? 0).toDouble(),
        otherDeduction: (j['otherDeduction'] ?? 0).toDouble(),
        note: j['note'] ?? '',
      );
}

/// A working pattern, e.g. "Kahwin 07:00–23:00". Times are HH:mm; an end
/// earlier than the start runs past midnight.
class Shift {
  Shift({required this.id, required this.name, required this.start, required this.end});
  final String id;
  String name, start, end;

  bool get overnight => end.compareTo(start) <= 0;
  String get label => '$name $start–$end';

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'start': start, 'end': end};
  factory Shift.fromJson(Map<String, dynamic> j) =>
      Shift(id: j['id'], name: j['name'] ?? '', start: j['start'] ?? '09:00', end: j['end'] ?? '18:00');
}

/// Kind of studio job with the usual commission per person.
class JobType {
  JobType({required this.id, required this.name, required this.rate});
  final String id;
  String name;
  double rate;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'rate': rate};
  factory JobType.fromJson(Map<String, dynamic> j) =>
      JobType(id: j['id'], name: j['name'] ?? '', rate: (j['rate'] ?? 0).toDouble());
}

List<JobType> defaultJobTypes() => [
      JobType(id: 'kahwin', name: 'Penggambaran kahwin', rate: 150),
      JobType(id: 'event', name: 'Majlis / event', rate: 100),
      JobType(id: 'studio', name: 'Sesi studio', rate: 30),
      JobType(id: 'album', name: 'Edit album', rate: 50),
    ];

/// A job done for a client, with the staff who worked on it and the
/// commission each earns. Commission is paid with that month's salary.
class Job {
  Job({
    required this.id,
    required this.date,
    required this.title,
    required this.typeId,
    required this.staff,
    this.note = '',
    required this.createdAt,
    this.branchId = '',
  });

  final String id;
  String date; // yyyy-mm-dd
  String title, typeId, note;
  String branchId; // '' = main branch
  Map<String, double> staff; // empId -> commission
  final DateTime createdAt;

  double get total => staff.values.fold(0.0, (s, v) => s + v);

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date,
        'title': title,
        'typeId': typeId,
        'staff': staff,
        'note': note,
        'createdAt': createdAt.toIso8601String(),
        'branchId': branchId,
      };

  factory Job.fromJson(Map<String, dynamic> j) => Job(
        id: j['id'],
        date: j['date'],
        title: j['title'] ?? '',
        typeId: j['typeId'] ?? '',
        staff: (j['staff'] as Map? ?? {}).map((k, v) => MapEntry(k as String, (v as num).toDouble())),
        note: j['note'] ?? '',
        createdAt: DateTime.parse(j['createdAt']),
        branchId: j['branchId'] ?? '',
      );
}
