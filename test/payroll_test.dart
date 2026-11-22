// Expected values are read from the official tables, or are LHDN's own
// worked examples (PCB 2026 specification, Exhibit 5) and cases checked
// against LHDN's online PCB calculator (2026).
import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/payroll.dart';

int sen(double rm) => toSen(rm);

void main() {
  group('KWSP Third Schedule', () {
    test('Part A bands', () {
      expect(epfSen(sen(10)), (ee: 0, er: 0));
      expect(epfSen(sen(3000)), (ee: sen(330), er: sen(390)));
      expect(epfSen(sen(5000)), (ee: sen(550), er: sen(650)));
      expect(epfSen(sen(5000.01)), (ee: sen(561), er: sen(612)));
    });
    test('above RM20,000: percentage, each share rounded up', () {
      expect(epfSen(sen(25000)), (ee: sen(2750), er: sen(3000)));
      expect(epfSen(sen(25000.50)), (ee: sen(2751), er: sen(3001)));
    });
    test('Malaysian 60 and above: employer 4% only (Part E)', () {
      expect(epfSen(sen(3000), age60: true), (ee: 0, er: sen(120)));
    });
    test('bonus month above RM5,000 keeps the 13% employer rate', () {
      final r = epfSen(sen(6000), bonus: sen(2000));
      expect(r.er, sen(780));
      expect(r.ee, sen(660));
    });
  });

  group('PERKESO, SKBBK and SIP', () {
    test('RM3,000', () {
      expect(socsoSen(sen(3000)), (ee: sen(14.75), er: sen(51.65)));
      expect(skbbkSen(sen(3000), '2026-11'), sen(22.15));
      expect(eisSen(sen(3000)), (ee: sen(5.90), er: sen(5.90)));
    });
    test('wage ceiling RM6,000', () {
      expect(socsoSen(sen(8000)), (ee: sen(29.75), er: sen(104.15)));
      expect(skbbkSen(sen(8000), '2026-11'), sen(44.65));
      expect(eisSen(sen(8000)), (ee: sen(11.90), er: sen(11.90)));
    });
    test('SKBBK starts with the June 2026 wage month', () {
      expect(skbbkSen(sen(3000), '2026-05'), 0);
      expect(skbbkSen(sen(3000), '2026-06'), sen(22.15));
    });
    test('60 and above: second category, no SIP', () {
      expect(socsoSen(sen(3000), age60: true), (ee: 0, er: sen(36.90)));
      expect(eisSen(sen(3000), age60: true), (ee: 0, er: 0));
    });
    test('band edges: RM2,900.00 and RM2,900.01', () {
      expect(socsoSen(sen(2900)).ee, sen(14.25));
      expect(socsoSen(sen(2900.01)).ee, sen(14.75));
    });
  });

  group('PCB (MTD)', () {
    test('LHDN worked examples 1-4 (category 3, 3 children, RM5,500)', () {
      int run(int month, {int x = 0, int lp1 = 0, int sumLp = 0}) => mtd(
            month: month,
            normal: sen(5500),
            epfNormal: sen(605),
            category: 3,
            children: 3,
            otherReliefs: lp1,
            history: MtdHistory(gross: sen(5500) * (month - 1), epf: sen(605) * (month - 1), mtd: x, reliefs: sumLp),
          ).net;
      expect(run(1), sen(110));
      expect(run(2, x: sen(110)), sen(110));
      expect(run(3, x: sen(220), lp1: sen(300)), sen(108.20));
      expect(run(4, x: sen(328.20), lp1: sen(300), sumLp: sen(300)), sen(106.20));
    });
    test('single RM5,000 in January', () {
      expect(mtd(month: 1, normal: sen(5000), epfNormal: sen(550)).net, sen(110));
    });
    test('category 2 with 2 children, RM9,500', () {
      expect(mtd(month: 1, normal: sen(9500), epfNormal: sen(1045), category: 2, children: 2).net, sen(672.50));
    });
    test('low income: rebate wipes out the tax', () {
      expect(mtd(month: 1, normal: sen(2500), epfNormal: sen(275)).net, 0);
    });
    test('P = 35,000.07 stays in the rebate band (LHDN calculator gives 16.70)', () {
      expect(mtd(month: 1, normal: sen(4000), epfNormal: sen(440)).net, sen(16.70));
    });
    test('December after the RM4,000 EPF relief cap is used up', () {
      final r = mtd(
        month: 12,
        normal: sen(5000),
        epfNormal: sen(550),
        history: MtdHistory(gross: sen(55000), epf: sen(6050), mtd: sen(1210)),
      );
      expect(r.net, sen(110));
    });
    test('zakat is taken off the PCB', () {
      final r = mtd(month: 1, normal: sen(5000), epfNormal: sen(550), zakat: sen(50));
      expect(r.total, sen(110));
      expect(r.net, sen(60));
      expect(mtd(month: 1, normal: sen(5000), epfNormal: sen(550), zakat: sen(200)).net, 0);
    });
    test('a bonus adds PCB on top of the normal monthly amount', () {
      final base = mtd(month: 6, normal: sen(5000), epfNormal: sen(550),
          history: MtdHistory(gross: sen(25000), epf: sen(2750), mtd: sen(550)));
      final withBonus = mtd(month: 6, normal: sen(5000), epfNormal: sen(550), additional: sen(5000), epfAdditional: sen(550),
          history: MtdHistory(gross: sen(25000), epf: sen(2750), mtd: sen(550)));
      expect(withBonus.normal, base.normal);
      expect(withBonus.additional, greaterThan(0));
      // The whole bonus falls in the 6% band after EPF relief runs out:
      // (5,000 - EPF relief left) x 6%.
      expect(withBonus.additional % 5, 0);
    });
  });

  test('net pay for RM5,000, single, November 2026 (same salary all year)', () {
    final w = sen(5000);
    final e = epfSen(w), s = socsoSen(w), ei = eisSen(w), k = skbbkSen(w, '2026-11');
    // Earlier months: same pay, each month's PCB was RM110.
    final p = mtd(month: 11, normal: w, epfNormal: e.ee, history: MtdHistory(gross: w * 10, epf: e.ee * 10, mtd: sen(1100)));
    expect(w - e.ee - s.ee - ei.ee - k - p.net, sen(4268.20));
  });

  test('turning 60: new rates from the month after', () {
    final birth = DateTime(1966, 11, 10);
    expect(sixtyOrOlderFor(birth, '2026-11'), isFalse);
    expect(sixtyOrOlderFor(birth, '2026-12'), isTrue);
  });
}
