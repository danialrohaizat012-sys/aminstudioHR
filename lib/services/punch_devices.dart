import 'dart:async';
import 'dart:convert';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';

/// Result of asking the device where it is.
class LocationFix {
  const LocationFix({this.lat, this.lng, this.accuracy, this.error, this.mocked = false});
  final double? lat, lng, accuracy;
  final String? error; // shown to the employee when the fix failed
  final bool mocked; // Android reported a mock provider, or the fix is implausibly exact

  bool get ok => error == null && lat != null && lng != null;
}

/// GPS and camera access used by the punch screen. Tests replace
/// [punchDevices] with a fake.
abstract class PunchDevices {
  Future<LocationFix> locate();

  /// A small front-camera JPEG as base64, or null if the employee cancelled.
  Future<String?> selfie();

  /// A photo of a claim receipt as base64 JPEG, or null if cancelled.
  Future<String?> receipt();

  /// A photo of a medical certificate (camera or gallery), base64 JPEG, or
  /// null if cancelled.
  Future<String?> mcPhoto();

  /// A square-ish profile picture from the camera or gallery, base64 JPEG.
  Future<String?> profilePhoto({required bool camera});

  /// Street address for a coordinate, or null when the lookup fails.
  Future<String?> address(double lat, double lng);

  /// Phone model (or browser on the web), e.g. "iPhone 14 Plus".
  Future<String?> deviceName();
}

PunchDevices punchDevices = DevicePunchDevices();

/// How to switch location back on, in the words of the phone in hand.
String locationHelp() => switch (defaultTargetPlatform) {
      TargetPlatform.iOS =>
        'iPhone: buka Tetapan > Privasi & Keselamatan > Perkhidmatan Lokasi, hidupkan, kemudian pilih Laman Web Safari > '
            '"Semasa Menggunakan App". Tutup app ini sepenuhnya dan buka semula.',
      TargetPlatform.android =>
        'Android: tarik ke bawah dari atas skrin dan hidupkan Lokasi. Jika masih disekat: Tetapan > Apl > Chrome > '
            'Kebenaran > Lokasi > Benarkan (atau tekan ikon di sebelah alamat laman > Kebenaran > Lokasi).',
      _ => 'Benarkan lokasi untuk laman ini dalam tetapan pelayar, kemudian cuba lagi.',
    };

/// How to allow the camera, for the selfie.
String cameraHelp() => switch (defaultTargetPlatform) {
      TargetPlatform.iOS => 'iPhone: Tetapan > Safari > Kamera > Tanya atau Benarkan. Tutup app ini dan buka semula.',
      TargetPlatform.android => 'Android: Tetapan > Apl > Chrome > Kebenaran > Kamera > Benarkan.',
      _ => 'Benarkan kamera untuk laman ini dalam tetapan pelayar.',
    };

class DevicePunchDevices implements PunchDevices {
  @override
  Future<LocationFix> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return LocationFix(error: 'Lokasi (GPS) telefon dimatikan. ${locationHelp()}');
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) perm = await Geolocator.requestPermission();
      if (perm == LocationPermission.denied) {
        return LocationFix(error: 'Kebenaran lokasi ditolak. ${locationHelp()}');
      }
      if (perm == LocationPermission.deniedForever) {
        return LocationFix(error: 'Kebenaran lokasi disekat. ${locationHelp()}');
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 20),
        ),
      );
      return LocationFix(
        lat: p.latitude,
        lng: p.longitude,
        accuracy: p.accuracy,
        // Real GPS never reports 0 m accuracy; spoofing apps often do.
        mocked: p.isMocked || p.accuracy == 0,
      );
    } on TimeoutException {
      return const LocationFix(error: 'Lokasi mengambil masa terlalu lama. Cuba di kawasan terbuka.');
    } catch (_) {
      return LocationFix(error: 'Lokasi tidak dapat dibaca. ${locationHelp()}');
    }
  }

  @override
  Future<String?> selfie() async {
    final file = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 480,
      maxHeight: 480,
      imageQuality: 60,
    );
    if (file == null) return null;
    return base64Encode(await file.readAsBytes());
  }

  @override
  Future<String?> profilePhoto({required bool camera}) async {
    final file = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      preferredCameraDevice: CameraDevice.front,
      maxWidth: 400,
      maxHeight: 400,
      imageQuality: 75,
    );
    if (file == null) return null;
    return base64Encode(await file.readAsBytes());
  }

  @override
  Future<String?> mcPhoto() async {
    // On phones the browser offers camera or photo library; resizing also
    // turns iPhone HEIC photos into JPEG.
    final file = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600, imageQuality: 75);
    if (file == null) return null;
    return base64Encode(await file.readAsBytes());
  }

  @override
  Future<String?> receipt() async {
    final file = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1200, imageQuality: 70);
    if (file == null) return null;
    return base64Encode(await file.readAsBytes());
  }

  // OpenStreetMap Nominatim: free, max 1 request per second, which suits one
  // lookup per punch for a small shop. Use a paid geocoder at larger scale.
  @override
  Future<String?> address(double lat, double lng) async {
    try {
      final uri = Uri.https('nominatim.openstreetmap.org', '/reverse', {
        'format': 'jsonv2',
        'lat': '$lat',
        'lon': '$lng',
        'zoom': '18',
        'accept-language': 'ms,en',
      });
      final res = await http
          .get(uri, headers: kIsWeb ? const {} : const {'User-Agent': 'AminStudioHR/1.0'})
          .timeout(const Duration(seconds: 6));
      if (res.statusCode != 200) return null;
      final name = (jsonDecode(res.body) as Map)['display_name'] as String?;
      if (name == null) return null;
      // Drop the trailing country for a shorter line.
      return name.replaceAll(RegExp(r',\s*Malaysia\s*$'), '');
    } catch (_) {
      return null;
    }
  }

  @override
  Future<String?> deviceName() async {
    try {
      final info = DeviceInfoPlugin();
      if (kIsWeb) {
        final w = await info.webBrowserInfo;
        final browser = w.browserName.name;
        final os = w.platform ?? '';
        return '${browser[0].toUpperCase()}${browser.substring(1)} · $os';
      }
      switch (defaultTargetPlatform) {
        case TargetPlatform.android:
          final a = await info.androidInfo;
          return '${a.manufacturer} ${a.model}';
        case TargetPlatform.iOS:
          final i = await info.iosInfo;
          return i.modelName;
        default:
          return null;
      }
    } catch (_) {
      return null;
    }
  }
}
