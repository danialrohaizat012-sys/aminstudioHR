// A small .xlsx writer: sheets of rows, a bold frozen header, numbers stored
// as numbers. Enough for exports that open in Excel, Google Sheets and
// Numbers, without pulling in a spreadsheet package.

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';

class XlsxSheet {
  XlsxSheet(this.name, this.header, this.rows);
  final String name; // at most 31 characters, no []:*?/\
  final List<String> header;
  final List<List<Object?>> rows; // String, num or null
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    // Characters XML 1.0 does not allow.
    .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');

String _col(int i) {
  var n = i + 1, s = '';
  while (n > 0) {
    final m = (n - 1) % 26;
    s = String.fromCharCode(65 + m) + s;
    n = (n - 1) ~/ 26;
  }
  return s;
}

String _cell(int c, int r, Object? v, {bool bold = false}) {
  final ref = '${_col(c)}$r';
  final style = bold ? ' s="1"' : '';
  if (v == null) return '';
  if (v is num && v.isFinite) return '<c r="$ref"$style><v>$v</v></c>';
  return '<c r="$ref" t="inlineStr"$style><is><t xml:space="preserve">${_esc('$v')}</t></is></c>';
}

String _sheetXml(XlsxSheet s) {
  final widths = List<int>.generate(s.header.length, (i) => s.header[i].length);
  for (final row in s.rows) {
    for (var i = 0; i < row.length && i < widths.length; i++) {
      final len = '${row[i] ?? ''}'.length;
      if (len > widths[i]) widths[i] = len;
    }
  }
  final cols = [
    for (var i = 0; i < widths.length; i++)
      '<col min="${i + 1}" max="${i + 1}" width="${(widths[i] + 2).clamp(8, 60)}" customWidth="1"/>',
  ].join();
  final b = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
    ..write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">')
    ..write('<sheetViews><sheetView workbookViewId="0"><pane ySplit="1" topLeftCell="A2" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>')
    ..write('<cols>$cols</cols><sheetData>')
    ..write('<row r="1">${[for (var i = 0; i < s.header.length; i++) _cell(i, 1, s.header[i], bold: true)].join()}</row>');
  for (var r = 0; r < s.rows.length; r++) {
    final row = s.rows[r];
    b.write('<row r="${r + 2}">${[for (var i = 0; i < row.length; i++) _cell(i, r + 2, row[i])].join()}</row>');
  }
  b.write('</sheetData></worksheet>');
  return b.toString();
}

Uint8List buildXlsx(List<XlsxSheet> sheets) {
  final a = Archive();
  void add(String name, String text) => a.addFile(ArchiveFile.bytes(name, utf8.encode(text)));
  add('[Content_Types].xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
      '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      '<Default Extension="xml" ContentType="application/xml"/>'
      '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      '${[for (var i = 1; i <= sheets.length; i++) '<Override PartName="/xl/worksheets/sheet$i.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'].join()}'
      '</Types>');
  add('_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>');
  add('xl/workbook.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
      'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      '${[for (var i = 0; i < sheets.length; i++) '<sheet name="${_esc(sheets[i].name)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>'].join()}'
      '</sheets></workbook>');
  add('xl/_rels/workbook.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
      '${[for (var i = 0; i < sheets.length; i++) '<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>'].join()}'
      '<Relationship Id="rId${sheets.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
      '</Relationships>');
  add('xl/styles.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?><styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<fonts count="2"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="2"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/></cellXfs>'
      '</styleSheet>');
  for (var i = 0; i < sheets.length; i++) {
    add('xl/worksheets/sheet${i + 1}.xml', _sheetXml(sheets[i]));
  }
  return ZipEncoder().encodeBytes(a);
}
