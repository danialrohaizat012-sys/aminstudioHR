import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/services/xlsx.dart';

void main() {
  test('xlsx holds sheets, escaped text and numbers', () {
    final bytes = buildXlsx([
      XlsxSheet('Pekerja', ['Nama', 'Gaji'], [
        ['Ali & <Abu> "A"', 3000.5],
        [null, 12],
      ]),
      XlsxSheet('Kosong', ['A'], []),
    ]);
    final zip = ZipDecoder().decodeBytes(bytes);
    String file(String n) => utf8.decode(zip.findFile(n)!.content as List<int>);
    expect(file('xl/workbook.xml'), contains('name="Pekerja"'));
    expect(file('xl/workbook.xml'), contains('name="Kosong"'));
    final s1 = file('xl/worksheets/sheet1.xml');
    expect(s1, contains('Ali &amp; &lt;Abu&gt; &quot;A&quot;'));
    expect(s1, contains('<c r="B2"><v>3000.5</v></c>'));
    expect(s1, contains('<c r="B3"><v>12</v></c>'));
    expect(s1, isNot(contains('r="A3"')));
    expect(file('[Content_Types].xml'), contains('sheet2.xml'));
  });
}
