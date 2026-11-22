// Malaysian statutory contributions and monthly tax deduction (PCB / MTD).
//
// Everything is computed in whole sen (int) from the official tables in
// statutory_tables.dart, so the payslip shows exactly what the schedules say:
//
//  * KWSP: Third Schedule (from 1 Oct 2025). Part A below 60, Part E for
//    Malaysians 60 and above. Band amounts up to RM20,000; above that the
//    percentage, each share rounded up to the next ringgit.
//  * PERKESO (Act 4) and SIP (Act 800): band tables, RM6,000 ceiling.
//    60 and above: employment injury scheme only (employer pays), no SIP.
//  * SKBBK / LINDUNG 24 Jam: employee-only column of the Act 4 table, from
//    the June 2026 wage month. Local employees may opt out.
//  * PCB: LHDN "Spesifikasi Kaedah Pengiraan Berkomputer PCB 2026",
//    normal and additional remuneration, zakat, the RM4,000 EPF relief cap,
//    2-decimal truncation, rounding up to the next 5 sen, and no deduction
//    under RM10.

import 'dart:math' as math;

import 'statutory_tables.dart';

/// Ordinary rate of pay per hour under the Employment Act: monthly / 26 / 8.
double hourlyOrp(double monthlyBasic) => monthlyBasic / 26 / 8;

double round2(double v) => (v * 100).roundToDouble() / 100;

int toSen(double rm) => (rm * 100).round();
double toRm(int sen) => sen / 100;

int _ceilRinggit(double sen) => ((sen - 1e-6) / 100).ceil() * 100;

// ------------------------------------------------------------------- KWSP

/// Employee and employer KWSP for one month, in sen.
///
/// [wage] is everything that counts as wages for KWSP (overtime does not).
/// [bonus] is the part of [wage] that is a bonus: when normal wages are
/// RM5,000 or less, the employer keeps paying 13% on the bonus month,
/// worked out as a percentage (Third Schedule note).
({int ee, int er}) epfSen(int wage, {bool age60 = false, int bonus = 0}) {
  if (wage <= 0) return (ee: 0, er: 0);
  final table = age60 ? epfPartE : epfPartA;
  int eeRate() => age60 ? 0 : 11;
  int erRate(int w) => age60 ? 4 : (w <= 500000 ? 13 : 12);

  ({int ee, int er}) lookup(int w) {
    if (w > 2000000) {
      return (ee: _ceilRinggit(w * eeRate() / 100), er: _ceilRinggit(w * erRate(w) / 100));
    }
    for (final (upTo, er, ee) in table) {
      if (w <= upTo) return (ee: ee, er: er);
    }
    throw StateError('unreachable');
  }

  final r = lookup(wage);
  if (!age60 && bonus > 0 && wage > 500000 && wage - bonus <= 500000) {
    return (ee: r.ee, er: _ceilRinggit(wage * 13 / 100));
  }
  return r;
}

// --------------------------------------------------------- PERKESO and SIP

T _band<T>(List<T> table, int wage, int Function(T) above, int? Function(T) upTo) {
  for (final row in table) {
    final u = upTo(row);
    if (wage > above(row) && (u == null || wage <= u)) return row;
  }
  return table.first;
}

/// PERKESO Act 4 in sen. Below 60: first category (employment injury +
/// invalidity). 60 and above: second category, employer only.
({int ee, int er}) socsoSen(int wage, {bool age60 = false}) {
  if (wage <= 0) return (ee: 0, er: 0);
  final r = _band(socsoTable, wage, (r) => r.$1, (r) => r.$2);
  return age60 ? (ee: 0, er: r.$5) : (ee: r.$4, er: r.$3);
}

/// SIP / EIS (Act 800) in sen. Not payable from age 60.
({int ee, int er}) eisSen(int wage, {bool age60 = false}) {
  if (wage <= 0 || age60) return (ee: 0, er: 0);
  final r = _band(eisTable, wage, (r) => r.$1, (r) => r.$2);
  return (ee: r.$4, er: r.$3);
}

/// SKBBK (LINDUNG 24 Jam) employee contribution in sen for [month] (yyyy-mm).
/// Starts with the June 2026 wage month. The 0.75% table applies until
/// May 2028; LHDN/PERKESO publish new tables for the 1.00% phase.
int skbbkSen(int wage, String month) {
  if (wage <= 0 || month.compareTo('2026-06') < 0) return 0;
  return _band(skbbkTable, wage, (r) => r.$1, (r) => r.$2).$3;
}

// --------------------------------------------------------------- PCB / MTD

/// What was paid earlier in the same calendar year (all in sen).
class MtdHistory {
  const MtdHistory({this.gross = 0, this.epf = 0, this.mtd = 0, this.zakat = 0, this.reliefs = 0});

  /// ΣY: taxable remuneration paid in earlier months (normal + additional).
  final int gross;

  /// ΣK: employee KWSP on that remuneration.
  final int epf;

  /// X: PCB already deducted.
  final int mtd;

  /// Z: zakat already paid through payroll in earlier months.
  final int zakat;

  /// ΣLP: other reliefs claimed through payroll (Borang TP1) earlier.
  final int reliefs;
}

class MtdResult {
  const MtdResult({required this.normal, required this.additional, required this.total, required this.net});

  /// PCB on normal remuneration for this month (sen, rounded).
  final int normal;

  /// PCB on additional remuneration such as bonus (sen, rounded).
  final int additional;

  /// normal + additional, before zakat; 0 when below RM10.
  final int total;

  /// What is deducted: total minus this month's zakat, never negative.
  final int net;
}

const _reliefIndividual = 900000;
const _reliefSpouse = 400000;
const _reliefChild = 200000;
const _epfCap = 400000;

/// Tax for the year on chargeable income [p] (sen), using Table 1.
/// The band and its rebate are picked on P floored to whole ringgit, as
/// LHDN's own PCB calculator does; the cents still count in (P − M).
int _taxOn(int p, int category) {
  final floored = (p ~/ 100) * 100;
  for (final (above, upTo, m, r, b13, b2) in mtdTable) {
    if (floored > above && (upTo == null || floored <= upTo)) {
      return ((p - m) * r) ~/ 100 + (category == 2 ? b2 : b13);
    }
  }
  return 0; // P of RM5,000 or less: no tax
}

/// Truncate to the sen (already integer), then round up to the next 5 sen.
int _up5(int sen) => sen <= 0 ? 0 : ((sen + 4) ~/ 5) * 5;

/// Monthly tax deduction for a resident employee, LHDN computerised method.
///
/// [month] is 1-12. [normal] is this month's normal remuneration (Y1) and
/// [epfNormal] the employee KWSP on it (K1, before the RM4,000 cap).
/// [additional] is additional remuneration such as a bonus (Yt) and
/// [epfAdditional] the KWSP on it (Kt). [zakat] is this month's zakat.
MtdResult mtd({
  required int month,
  required int normal,
  required int epfNormal,
  int additional = 0,
  int epfAdditional = 0,
  int category = 1,
  int children = 0,
  int zakat = 0,
  int otherReliefs = 0,
  MtdHistory history = const MtdHistory(),
}) {
  final n = 12 - month;
  final k = math.min(history.epf, _epfCap);
  final k1 = math.max(0, math.min(epfNormal, _epfCap - k));
  final k2 = n == 0 ? 0 : math.min(k1, (_epfCap - k - k1) ~/ n);
  final reliefs = _reliefIndividual +
      (category == 2 ? _reliefSpouse : 0) +
      (category == 1 ? 0 : _reliefChild * children) +
      history.reliefs +
      otherReliefs;
  final pastNet = history.gross - k;

  // Normal remuneration: project this month's pay over the rest of the year.
  final pNormal = pastNet + (normal - k1) + (normal - k2) * n - reliefs;
  final taxNormal = _taxOn(pNormal, category);
  final rawNormal = (taxNormal - (history.zakat + history.mtd)) ~/ (n + 1);
  final mtdNormal = _up5(rawNormal);

  // Additional remuneration: tax for the year with it, less what normal
  // pay accounts for (X + this month's normal PCB × (n + 1)).
  var mtdAdditional = 0;
  if (additional > 0) {
    final kt = math.max(0, math.min(epfAdditional, _epfCap - k - k1 - k2 * n));
    final pAll = pNormal + (additional - kt);
    final taxAll = _taxOn(pAll, category);
    mtdAdditional = _up5(taxAll - (history.zakat + history.mtd + mtdNormal * (n + 1)));
  }

  var total = mtdNormal + mtdAdditional;
  if (total < 1000) total = 0; // LHDN: no deduction when PCB is below RM10
  return MtdResult(
    normal: total == 0 ? 0 : mtdNormal,
    additional: total == 0 ? 0 : mtdAdditional,
    total: total,
    net: math.max(0, total - zakat),
  );
}

/// Age in whole years on [at], or null without a date of birth.
int? ageOn(DateTime? birth, DateTime at) {
  if (birth == null) return null;
  var a = at.year - birth.year;
  if (at.month < birth.month || (at.month == birth.month && at.day < birth.day)) a--;
  return a;
}

/// Contributions switch to the 60-and-above rates from the month after the
/// employee turns 60, so this checks the age on the last day of the month
/// before [month] (yyyy-mm).
bool sixtyOrOlderFor(DateTime? birth, String month) {
  final p = month.split('-');
  final lastOfPrev = DateTime(int.parse(p[0]), int.parse(p[1]), 0);
  return (ageOn(birth, lastOfPrev) ?? 0) >= 60;
}
