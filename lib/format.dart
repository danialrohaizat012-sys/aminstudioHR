// Formatting helpers in Bahasa Melayu. Kept local (no intl package) so the
// app needs no locale data to start.

const monthsMs = [
  'Januari', 'Februari', 'Mac', 'April', 'Mei', 'Jun',
  'Julai', 'Ogos', 'September', 'Oktober', 'November', 'Disember',
];
const daysMs = ['Isnin', 'Selasa', 'Rabu', 'Khamis', 'Jumaat', 'Sabtu', 'Ahad'];

String two(int n) => n.toString().padLeft(2, '0');

/// yyyy-mm-dd
String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// yyyy-mm
String ym(DateTime d) => '${d.year}-${two(d.month)}';

String hm(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

DateTime parseYmd(String s) => DateTime.parse(s);

String fmtDate(String? s) {
  if (s == null || s.isEmpty) return '—';
  final d = parseYmd(s);
  return '${d.day} ${monthsMs[d.month - 1].substring(0, 3)} ${d.year}';
}

String fmtShort(String? s) {
  if (s == null || s.isEmpty) return '—';
  final d = parseYmd(s);
  return '${d.day} ${monthsMs[d.month - 1].substring(0, 3)}';
}

String longDate(DateTime d) =>
    '${daysMs[d.weekday - 1]}, ${d.day} ${monthsMs[d.month - 1]} ${d.year}';

String monthLabel(String ymKey) {
  final p = ymKey.split('-');
  return '${monthsMs[int.parse(p[1]) - 1]} ${p[0]}';
}

String addMonths(String ymKey, int n) {
  final p = ymKey.split('-');
  final d = DateTime(int.parse(p[0]), int.parse(p[1]) + n, 1);
  return ym(d);
}

/// RM 1,234.50
String rm(num v) {
  final neg = v < 0;
  final fixed = v.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final buf = StringBuffer();
  final s = parts[0];
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) buf.write(',');
    buf.write(s[i]);
  }
  return '${neg ? '−' : ''}RM ${buf.toString()}.${parts[1]}';
}

String daysLabel(double d) =>
    d == d.roundToDouble() ? '${d.toInt()} hari' : '${d.toStringAsFixed(1)} hari';

double hoursBetween(String? a, String? b) {
  if (a == null || b == null) return 0;
  int m(String t) {
    final p = t.split(':');
    return int.parse(p[0]) * 60 + int.parse(p[1]);
  }

  final diff = (m(b) - m(a)) / 60;
  return diff < 0 ? 0 : diff;
}

String ago(DateTime t) {
  final d = DateTime.now().difference(t).inDays;
  if (d <= 0) return 'hari ini';
  if (d == 1) return 'semalam';
  return '$d hari lalu';
}

String tenure(DateTime join) {
  final now = DateTime.now();
  var months = (now.year - join.year) * 12 + now.month - join.month;
  if (months < 0) return 'Belum mula';
  final y = months ~/ 12;
  months %= 12;
  final parts = [if (y > 0) '$y thn', if (months > 0) '$months bln'];
  return parts.isEmpty ? 'Baru' : parts.join(' ');
}

/// 485 -> "8j 05m", 42 -> "42m".
String fmtMinutes(int m) {
  if (m < 60) return '${m}m';
  return '${m ~/ 60}j ${two(m % 60)}m';
}

const _units = ['', 'Satu', 'Dua', 'Tiga', 'Empat', 'Lima', 'Enam', 'Tujuh', 'Lapan', 'Sembilan'];

String _below1000(int n) {
  final out = <String>[];
  final h = n ~/ 100, rest = n % 100;
  if (h == 1) out.add('Seratus');
  if (h > 1) out.add('${_units[h]} Ratus');
  if (rest >= 20) {
    out.add('${_units[rest ~/ 10]} Puluh');
    if (rest % 10 > 0) out.add(_units[rest % 10]);
  } else if (rest >= 12) {
    out.add('${_units[rest - 10]} Belas');
  } else if (rest == 11) {
    out.add('Sebelas');
  } else if (rest == 10) {
    out.add('Sepuluh');
  } else if (rest > 0) {
    out.add(_units[rest]);
  }
  return out.join(' ');
}

/// A whole number in Malay words: 2345 -> "Dua Ribu Tiga Ratus Empat Puluh Lima".
String malayNumber(int n) {
  if (n == 0) return 'Kosong';
  final parts = <String>[];
  final b = n ~/ 1000000000, m = (n ~/ 1000000) % 1000, t = (n ~/ 1000) % 1000, r = n % 1000;
  if (b > 0) parts.add('${_below1000(b)} Bilion');
  if (m > 0) parts.add('${_below1000(m)} Juta');
  if (t == 1) parts.add('Seribu');
  if (t > 1) parts.add('${_below1000(t)} Ribu');
  if (r > 0) parts.add(_below1000(r));
  return parts.join(' ');
}

/// Amount in words as written on Malaysian cheques and payslips:
/// "Ringgit Malaysia Dua Ribu Lima Ratus dan Sen Lima Puluh Sahaja".
String ringgitInWords(double amount) {
  final sen = (amount.abs() * 100).round();
  final r = sen ~/ 100, c = sen % 100;
  final words = 'Ringgit Malaysia ${malayNumber(r)}${c > 0 ? ' dan Sen ${malayNumber(c)}' : ''} Sahaja';
  return amount < 0 ? 'Tolak $words' : words;
}

const _ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve',
  'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'];
const _tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];

String _en1000(int n) {
  final out = <String>[];
  if (n >= 100) out.add('${_ones[n ~/ 100]} Hundred');
  final r = n % 100;
  if (r >= 20) {
    out.add(r % 10 == 0 ? _tens[r ~/ 10] : '${_tens[r ~/ 10]}-${_ones[r % 10]}');
  } else if (r > 0) {
    out.add(_ones[r]);
  }
  return out.join(' ');
}

/// A whole number in English words: 2345 -> "Two Thousand Three Hundred Forty-Five".
String englishNumber(int n) {
  if (n == 0) return 'Zero';
  final parts = <String>[];
  for (final (size, name) in const [(1000000000, 'Billion'), (1000000, 'Million'), (1000, 'Thousand')]) {
    if (n >= size) {
      parts.add('${_en1000(n ~/ size)} $name');
      n %= size;
    }
  }
  if (n > 0) parts.add(_en1000(n));
  return parts.join(' ');
}

/// "Ringgit Malaysia Two Thousand Five Hundred and Cents Fifty Only".
String ringgitInEnglish(double amount) {
  final sen = (amount.abs() * 100).round();
  final r = sen ~/ 100, c = sen % 100;
  final words = 'Ringgit Malaysia ${englishNumber(r)}${c > 0 ? ' and Cents ${englishNumber(c)}' : ''} Only';
  return amount < 0 ? 'Minus $words' : words;
}
