// Password protection for generated PDFs: the PDF Standard Security Handler,
// revision 3 (RC4, 128-bit key), as specified in ISO 32000-1 §7.6.3. Every
// PDF reader (Adobe, Chrome, Preview, phone viewers) opens these and asks for
// the password.
//
// The owner password is random, so nobody can strip the protection with a
// known owner password; printing and copying stay allowed for the reader.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
// The low-level PDF object types are not exported by package:pdf.
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/num.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/object_base.dart';
// ignore: implementation_imports
import 'package:pdf/src/pdf/format/string.dart';

const _pad = <int>[
  0x28, 0xBF, 0x4E, 0x5E, 0x4E, 0x75, 0x8A, 0x41, 0x64, 0x00, 0x4E, 0x56, 0xFF, 0xFA, 0x01, 0x08, //
  0x2E, 0x2E, 0x00, 0xB6, 0xD0, 0x68, 0x3E, 0x80, 0x2F, 0x0C, 0xA9, 0xFE, 0x64, 0x53, 0x69, 0x7A,
];

/// Print (bit 3), copy (bit 5) and high-quality print (bit 12) allowed;
/// reserved bits as revision 3 requires.
const _permissions = -1836; // 0xFFFFF8D4

Uint8List rc4(List<int> key, List<int> data) {
  final s = List<int>.generate(256, (i) => i);
  var j = 0;
  for (var i = 0; i < 256; i++) {
    j = (j + s[i] + key[i % key.length]) & 0xFF;
    final t = s[i];
    s[i] = s[j];
    s[j] = t;
  }
  final out = Uint8List(data.length);
  var i = 0;
  j = 0;
  for (var k = 0; k < data.length; k++) {
    i = (i + 1) & 0xFF;
    j = (j + s[i]) & 0xFF;
    final t = s[i];
    s[i] = s[j];
    s[j] = t;
    out[k] = data[k] ^ s[(s[i] + s[j]) & 0xFF];
  }
  return out;
}

List<int> _padded(String password) {
  final b = password.codeUnits.map((c) => c & 0xFF).take(32).toList();
  return [...b, ..._pad.take(32 - b.length)];
}

List<int> _md5(List<int> b) => md5.convert(b).bytes;

class PdfPasswordEncryption extends PdfEncryption {
  PdfPasswordEncryption(PdfDocument document, {required String userPassword, String? ownerPassword}) : super(document) {
    final rnd = math.Random.secure();
    final owner = ownerPassword ?? String.fromCharCodes(List.generate(24, (_) => 0x21 + rnd.nextInt(90)));

    // Algorithm 3: the /O entry.
    var ok = _md5(_padded(owner));
    for (var i = 0; i < 50; i++) {
      ok = _md5(ok);
    }
    var o = rc4(ok, _padded(userPassword)).toList();
    for (var i = 1; i <= 19; i++) {
      o = rc4([for (final b in ok) b ^ i], o).toList();
    }

    // Algorithm 2: the file key, tied to the document ID.
    final id = document.documentID;
    var k = _md5([
      ..._padded(userPassword),
      ...o,
      _permissions & 0xFF,
      (_permissions >> 8) & 0xFF,
      (_permissions >> 16) & 0xFF,
      (_permissions >> 24) & 0xFF,
      ...id,
    ]);
    for (var i = 0; i < 50; i++) {
      k = _md5(k.sublist(0, 16));
    }
    _key = k.sublist(0, 16);

    // Algorithm 5: the /U entry.
    var u = rc4(_key, _md5([..._pad, ...id])).toList();
    for (var i = 1; i <= 19; i++) {
      u = rc4([for (final b in _key) b ^ i], u).toList();
    }

    params['/Filter'] = const PdfName('/Standard');
    params['/V'] = const PdfNum(2);
    params['/R'] = const PdfNum(3);
    params['/Length'] = const PdfNum(128);
    params['/P'] = const PdfNum(_permissions);
    params['/O'] = PdfString(Uint8List.fromList(o), format: PdfStringFormat.binary, encrypted: false);
    params['/U'] = PdfString(Uint8List.fromList([...u, ...List.filled(16, 0)]),
        format: PdfStringFormat.binary, encrypted: false);
  }

  late final List<int> _key;

  // Algorithm 1: a key per object.
  @override
  Uint8List encrypt(Uint8List input, PdfObjectBase object) {
    final n = object.objser, g = object.objgen;
    final key = _md5([..._key, n & 0xFF, (n >> 8) & 0xFF, (n >> 16) & 0xFF, g & 0xFF, (g >> 8) & 0xFF]);
    return rc4(key.sublist(0, 16), input);
  }
}
