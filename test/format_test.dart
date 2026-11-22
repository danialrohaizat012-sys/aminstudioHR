import 'package:flutter_test/flutter_test.dart';
import 'package:pejabat_hr/format.dart';

void main() {
  test('ringgit in Malay words', () {
    expect(malayNumber(1), 'Satu');
    expect(malayNumber(11), 'Sebelas');
    expect(malayNumber(15), 'Lima Belas');
    expect(malayNumber(100), 'Seratus');
    expect(malayNumber(1000), 'Seribu');
    expect(malayNumber(1110), 'Seribu Seratus Sepuluh');
    expect(malayNumber(21050), 'Dua Puluh Satu Ribu Lima Puluh');
    expect(malayNumber(100000), 'Seratus Ribu');
    expect(malayNumber(1200000), 'Satu Juta Dua Ratus Ribu');
    expect(ringgitInWords(4268.20), 'Ringgit Malaysia Empat Ribu Dua Ratus Enam Puluh Lapan dan Sen Dua Puluh Sahaja');
    expect(ringgitInWords(2500), 'Ringgit Malaysia Dua Ribu Lima Ratus Sahaja');
    expect(ringgitInWords(0.05), 'Ringgit Malaysia Kosong dan Sen Lima Sahaja');
  });

  test('ringgit in English words', () {
    expect(englishNumber(15), 'Fifteen');
    expect(englishNumber(45), 'Forty-Five');
    expect(englishNumber(2345), 'Two Thousand Three Hundred Forty-Five');
    expect(englishNumber(1000000), 'One Million');
    expect(ringgitInEnglish(4268.20), 'Ringgit Malaysia Four Thousand Two Hundred Sixty-Eight and Cents Twenty Only');
  });
}
