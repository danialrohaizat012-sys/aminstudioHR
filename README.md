# Amin Studio HR (Flutter)

Aplikasi mudah alih HR untuk SME Malaysia: kehadiran, cuti, tuntutan, lebih masa, kelulusan, penggajian (KWSP, PERKESO, SIP, PCB) dan slip gaji. Satu kod untuk Android, iOS dan web.


**Versi sebenar** (https://aminstudiohr.vercel.app) menggunakan pangkalan data Supabase: data dikongsi semua telefon, PIN disemak di pelayan, dan Row Level Security memastikan pekerja hanya nampak data sendiri. **Versi demo** (`?demo=1`) menggunakan data contoh dalam peranti. Panduan serahan, seni bina dan penyelenggaraan: [`docs/SERAH.md`](docs/SERAH.md).

## Jalankan

```bash
flutter pub get
flutter run            # pilih telefon, emulator atau Chrome
flutter test           # 38 ujian: caruman, cuti, kelulusan, gaji, punch, PIN, peranan, audit, peringatan
```

![Paparan pekerja](docs/screenshots/pekerja.png)
![Paparan pengurus HR](docs/screenshots/pengurus.png)

Dibina dan diuji dengan Flutter 3.50 (Dart 3.14). Material diimport melalui pakej `material_ui`, mengikut Flutter 3.47 ke atas.

## Akaun demo

Skrin log masuk menyenaraikan akaun contoh:

- **Nurul Huda Ismail** (Pengurus HR) nampak papan utama, kelulusan, pekerja dan penggajian.
- **Aisyah, Arun, Hafiz, Mei Ling** (pekerja) nampak punch masuk, baki cuti, permohonan dan slip gaji.

Data disimpan dalam peranti (`shared_preferences`). "Set semula data demo" di skrin log masuk memulihkan data contoh.

## Payroll

- Kiraan bulanan: gaji pokok, elaun, OT, bonus, komisen, komisen job, elaun tambahan, potongan lain, cuti tanpa gaji, tuntutan, zakat.
- **Caruman ikut jadual rasmi** (dalam sen, bukan peratus kasar): Jadual Ketiga KWSP (1 Okt 2025, Bahagian A dan E untuk 60 tahun ke atas), jadual PERKESO Akta 4 dan SIP Akta 800 (siling RM6,000), SKBBK / LINDUNG 24 Jam 0.75% mulai Jun 2026 (boleh dimatikan untuk pekerja yang tarik diri).
- **PCB ikut Spesifikasi Pengiraan Berkomputer PCB LHDN 2026**: kategori 1/2/3, anak, zakat, had pelepasan KWSP RM4,000, saraan tambahan (bonus), pendapatan terkumpul tahun ini, bundar ke atas 5 sen, tiada potongan bawah RM10. Diuji dengan 4 contoh rasmi LHDN.
- OT tidak dikenakan KWSP; bonus tidak dikenakan PERKESO/SIP.
- Draf boleh dilaras, kemudian dimuktamadkan untuk keluarkan slip kepada pekerja.
- **Slip gaji A4 profesional** (untuk permohonan pinjaman): logo, No. SSM, alamat, No. majikan KWSP/PERKESO/LHDN; No. KP, No. pekerja, No. KWSP/PERKESO/cukai; pendapatan dan potongan bersebelahan; gaji bersih dalam angka dan perkataan; caruman majikan; jumlah terkumpul tahun ini; kod pengesahan.
- Slip juga ada: baki cuti tahunan/sakit, OT ikut kadar (1.5x/2x/3x), kadar ORP sehari/sejam, kod QR ringkasan, cop & tandatangan (pilihan), versi Bahasa Inggeris, dan PDF dikunci dengan 6 digit akhir No. KP (RC4 128-bit, dibuka oleh semua pembaca PDF).
- Fon Inter (SIL OFL) dibenamkan supaya semua nama dicetak dengan betul.
- **Dokumen pinjaman bank:** slip 3 atau 6 bulan dalam satu PDF, Borang EA (C.P.8A) setiap pekerja, dan surat pengesahan jawatan & pendapatan (dikeluarkan pengurus, dengan cop dan tandatangan).
- Pekerja dimaklumkan dalam app bila slip baharu sedia; pengurus boleh hantar notis melalui WhatsApp atau emel.
- PDF lain: ringkasan gaji + senarai bayaran bank + caruman, ringkasan tahunan.

## Keselamatan

- Log masuk dengan **PIN 6 digit** (hash SHA-256 bergaram, bukan teks biasa). 5 cubaan salah mengunci akaun 5 minit. PIN demo: `246810`; tukar di Profil.
- Log keluar automatik selepas 10 minit tanpa aktiviti.
- Semua tindakan pengurus disemak dalam kod dan direkod dalam **Log audit** (Profil > Log audit).
- Gaji, No. KP dan akaun bank disorok sehingga ditekan "Tunjuk".
- Notis privasi (PDPA 2010) sebelum punch pertama. Lokasi palsu disekat.
- Laporan audit penuh: [`docs/AUDIT.md`](docs/AUDIT.md).

## Punch masuk / keluar

- **Lokasi telefon wajib.** Punch disekat jika lokasi (GPS) dimatikan atau kebenaran lokasi ditolak.
- **Selfie wajib** secara lalai sebagai bukti; pengurus boleh matikan.
- **Kawasan kedai.** Pengurus tetapkan lokasi kedai (guna lokasi semasa atau tampal koordinat dari Google Maps) dan radius 50 m hingga 1 km. Punch di luar radius perlu sebab dan ditanda untuk HR.
- **Papan kehadiran pengurus:** status setiap pekerja ikut hari, jarak dari kedai, selfie, sebab luar kawasan, dan pembetulan masa oleh HR.
- **Rehat:** pekerja tekan Mula/Tamat rehat (makan, solat); tempoh rehat ditolak dari jam bekerja.
- **Butiran setiap punch:** selfie, model telefon, alamat (OpenStreetMap) dengan pautan Google Maps, jadual sesi kerja dan rehat, tag Lewat/Balik awal/Luar kawasan.
- **Ringkasan bulanan** untuk HR/pemilik: jumlah hari dan minit lewat setiap pekerja, tarikh lewat, tiada rekod, cuti, balik awal dan jam bekerja.
- Tetapan ada di dashboard pengurus (kad "Tetapan punch") dan di Profil > Tetapan syarikat.

Di web, lokasi memerlukan HTTPS (Vercel sudah HTTPS) dan selfie dibuka melalui kamera atau pemilih fail pelayar.

## Cawangan

- Satu syarikat (satu No. SSM dan No. majikan), beberapa cawangan. Setiap cawangan ada nama, alamat, lokasi punch dan radius sendiri, serta minimum staf bekerja sehari.
- Setiap pekerja ditetapkan kepada satu cawangan (profil pekerja atau lajur "Cawangan" semasa import).
- Punch disemak dengan cawangan terdekat dan rekod menyimpan cawangan tempat punch.
- Penapis "Semua cawangan / Cawangan A / Cawangan B" di papan utama, kelulusan, kehadiran, ringkasan lewat, roster, pekerja, gaji (dengan kos gaji ikut cawangan), job dan kalendar pasukan.
- Kalendar pasukan beri amaran bila cuti menyebabkan staf cawangan kurang daripada minimum.
- Pengumuman boleh untuk semua atau satu cawangan; slip gaji menunjukkan cawangan.
- Data lama (satu lokasi kedai) dipindah automatik menjadi "Cawangan Utama".

## Operasi studio

- **Roster syif.** Pengurus tetapkan syif setiap pekerja ikut hari (Biasa, Kahwin 07:00–23:00, Petang, atau Off) dan salin roster minggu lepas. Lewat dan balik awal dikira ikut syif; kerja hari Jumaat melalui roster dikira hari bekerja. Pekerja nampak jadual 7 hari di skrin Kehadiran.
- **Job & komisen.** Rekod setiap job (kahwin, event, sesi studio, album) dengan staf terlibat dan komisen setiap orang. Komisen masuk gaji bulan itu dan tertera pada slip; job dikunci bila gaji dimuktamadkan.
- **Kalendar pasukan.** Paparan bulan: cuti umum, siapa cuti (lulus/menunggu), job dan perubahan syif.
- **Wizard permulaan.** Untuk syarikat sebenar: log masuk > "Mula syarikat baharu", kemudian wizard tetapkan waktu kerja, hari tutup, lokasi kedai, cuti umum dan import pekerja.
- **Import pekerja dari Excel/CSV.** Salin sel dari Excel/Google Sheets atau pilih fail CSV. Tajuk lajur Bahasa Melayu atau Inggeris; baris bermasalah (nama/No. KP berulang, gaji atau tarikh salah) ditunjuk sebelum import. Hak cuti minimum dan tempoh percubaan 3 bulan diisi automatik.

## Struktur

| Fail | Isi |
|---|---|
| `lib/models.dart` | Pekerja, permohonan (cuti/tuntutan/OT dalam satu jenis), kehadiran, slip gaji, tetapan |
| `lib/payroll.dart` | KWSP (pembundaran Jadual Ketiga), PERKESO & SIP (bracket RM100, siling RM6,000), PCB ringkas |
| `lib/store.dart` | `HrStore`: semua data dan tindakan, simpan ke peranti |
| `lib/theme.dart` | Tema Material 3, satu biru utama, warna status sahaja untuk oren/hijau/merah |
| `lib/screens/` | Skrin pekerja (utama, kehadiran, permohonan, slip) dan pengurus (utama, kelulusan, pekerja, gaji) |
| `lib/widgets/common.dart` | Komponen kongsi: kad seksyen, jalur angka, status, baris kelulusan |

## Langkah seterusnya untuk produksi

1. **Backend dan log masuk sebenar.** Ganti `load()`/`_save()` dalam `HrStore` dengan Supabase atau Firebase. Peraturan akses: pekerja hanya baca data sendiri; hanya pengurus boleh lulus dan ubah gaji.
2. **Punch dengan lokasi atau selfie** (`geolocator`, `camera`) untuk elak punch palsu.
3. **Notifikasi tolak** (FCM) bila permohonan diluluskan atau slip keluar.
4. **Slip gaji PDF** (`pdf`, `printing`).
5. **Semak kiraan caruman** dengan jadual rasmi KWSP/PERKESO dan Kalkulator PCB LHDN sebelum bayar gaji sebenar.

## Prototaip web

`prototype/pejabat-hr.html` ialah versi web satu halaman yang mendahului app ini (papan utama, kelulusan, penggajian, analitik, log audit dan pembantu AI). Ia direka untuk dijalankan sebagai Artifact di claude.ai dan menyimpan data melalui runtime itu; dibuka terus dalam pelayar, ia berjalan dalam mod demo.

## Deploy ke Vercel

Projek Vercel yang disambung ke repo ini membina versi web secara automatik setiap kali `main` dikemas kini. `vercel.json` memasang Flutter (versi dalam `scripts/vercel-install.sh`) semasa build dan menerbitkan `build/web`. Tiada tetapan tambahan diperlukan di papan pemuka Vercel; biarkan Framework Preset sebagai "Other".

## Jenama

Logo Amin Studio (kamera dengan huruf A dalam lensa) dilukis semula daripada signboard kedai. Sumber SVG ada dalam `docs/brand/`: `mark-rounded.svg` untuk web dan Android, `mark-full.svg` untuk iOS, `mark-maskable.svg` untuk ikon adaptif. Warna: kuning `#FFCE00`, hitam `#141414`, merah `#E0241B`.
