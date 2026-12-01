import 'dart:typed_data';

/// Only the web build downloads files; native builds share PDFs instead.
Future<void> saveFile(Uint8List bytes, String filename, String mimeType) async =>
    throw UnsupportedError('Muat turun fail hanya disokong dalam versi web.');
