# Audit Amin Studio HR (21 November 2026)

Skop: app Flutter dalam repo ini (Android, iOS, web PWA di Vercel). Audit meliputi ciri, UI/UX dan keselamatan, berdasarkan kod, ujian automatik dan percubaan di pelayar pada saiz telefon.

## 1. Kajian: apa yang biasa ada dalam HR app SME

| Kategori | Amalan biasa | Sumber |
|---|---|---|
| Layan diri pekerja | Mohon cuti, tuntutan, lihat slip gaji, kemas kini butiran, dari telefon | [Lattice](https://lattice.com/articles/small-business-hr-software), [Gusto](https://gusto.com/resources/guides/best-hr-software-small-business), [TalentHR](https://www.talenthr.io/blog/hr-apps) |
| Rekod & dokumen | Rekod pekerja berpusat, dokumen disulitkan semasa disimpan dan dihantar | [UKG](https://www.ukg.com/for-llms/learn/article-library/hr-leaders/hr-guide-how-choose-best-hr-software-features-your-organization), [Faqtic](https://erzbmzxtdjinuivizctx.supabase.co/functions/v1/render-markdown/blog/top-hr-software-features) |
| Malaysia | Cuti, kehadiran dan tuntutan terus ke gaji; KWSP, PERKESO, SIP, PCB, HRDF; Borang EA; CP39 | [Swingvy](https://www.swingvy.com/blog-my/choose-hr-software-hr-system-guide), [Byte HR](https://byte-hr.com/my/blog/top-hr-software-malaysia), [Employment Hero](https://employmenthero.com/my/hr-software/) |
| Kehadiran mudah alih | GPS + geofence, selfie (lebih baik dengan liveness), sekat lokasi palsu, jejak audit, notis persetujuan, laluan sandaran bila gagal | [greytHR](https://www.greythr.com/employee-mobile-app/answers/Z2EA7vGySRep0uj16KdRYw), [Talenta](https://www.talenta.co/en/features/liveness-validation), [Easywork](https://easywork.freshdesk.com/support/solutions/articles/44001902074-how-easywork-against-employees-cheating-in-attendance), [UEA paper](https://ueaeprints.uea.ac.uk/93712/1/Paper_104_Fraud_Mitigation_in_Attendance_Monitoring_Systems.pdf) |
| Kawalan pengurus | Kawal akses, rekod tepat, uji pandangan pekerja dan admin | [HiBob](https://www.hibob.com/hr-tools/how-to-choose-hr-software-small-business-checklist/) |

Kebanyakan sumber ialah blog vendor; dakwaan produk tidak disahkan secara bebas.

## 2. Keselamatan

| # | Penemuan | Keterukan | Status |
|---|---|---|---|
| S1 | Sesiapa boleh log masuk sebagai mana-mana akaun (termasuk pengurus) tanpa kata laluan | Kritikal | **Dibaiki**: PIN 6 digit, hash SHA-256 bergaram per akaun, PIN lemah (111111, 123456) ditolak |
| S2 | Tiada had cubaan log masuk | Tinggi | **Dibaiki**: 5 cubaan salah, akaun dikunci 5 minit |
| S3 | `saveEmployee`, `postAnnouncement`, `updateSettings`, `setOffice` tidak semak peranan admin dalam kod | Tinggi | **Dibaiki**: semua tindakan pengurus disemak dalam `HrStore`, bukan hanya disorok di skrin |
| S4 | Pengurus boleh meluluskan permohonan sendiri | Sederhana | **Dibaiki**: disekat |
| S5 | Tiada jejak audit untuk perubahan gaji, kelulusan, pembetulan kehadiran | Tinggi | **Dibaiki**: Log audit (siapa, apa, bila, nilai lama → baru), 500 rekod terkini, boleh dicari |
| S6 | Borang pekerja boleh menimpa PIN/persetujuan | Sederhana | **Dibaiki**: kelayakan dan persetujuan dikekalkan semasa simpan |
| S7 | Telefon yang ditinggalkan kekal log masuk | Sederhana | **Dibaiki**: log keluar automatik selepas 10 minit tanpa sentuhan |
| S8 | Gaji, No. KP dan akaun bank terpapar terus | Rendah | **Dibaiki**: disorok sehingga pengurus tekan "Tunjuk" |
| S9 | Lokasi palsu (mock GPS) diterima | Tinggi | **Dibaiki**: Android `isMocked` dan ketepatan 0 m disekat |
| S10 | Punch tanpa lokasi | Tinggi | **Dibaiki** (versi sebelum): disekat di skrin dan di store |
| S11 | Tiada notis privasi untuk GPS dan selfie (PDPA 2010) | Sederhana | **Dibaiki**: notis dan persetujuan sebelum punch pertama, masa persetujuan direkod |
| S12 | Header keselamatan web tiada | Rendah | **Dibaiki**: HSTS, `X-Frame-Options: DENY`, `nosniff`, `Referrer-Policy`, `Permissions-Policy` (lokasi dan kamera untuk app ini sahaja) |
| S13 | Input tidak dihadkan (gaji, tuntutan, jam OT) | Rendah | **Dibaiki**: had nilai di borang dan di store |
| **R1** | **Semua data (termasuk selfie, gaji, hash PIN) disimpan dalam peranti tanpa penyulitan, dan setiap peranti ada salinan sendiri** | **Kritikal untuk guna sebenar** | **Belum**: perlu backend. Selagi tiada backend, semakan peranan hanya melindungi daripada pengguna biasa, bukan orang yang boleh baca storan pelayar |
| R2 | Selfie tiada semakan liveness/padanan muka | Sederhana | Belum: perlu perkhidmatan pengecaman muka |
| R3 | Pengesanan lokasi palsu di iOS dan web terhad (pelayar tidak dedahkan `isMocked`) | Sederhana | Belum: perlu app natif + semakan pelayan (cth. IP, Wi-Fi kedai) |
| R4 | Content-Security-Policy belum ditetapkan | Rendah | Belum: perlu diuji dengan muatan CanvasKit/fon Flutter |
| R5 | Pengekalan data (berapa lama selfie disimpan) belum ditetapkan | Rendah | Belum: tetapkan polisi, cth. padam selfie selepas 90 hari |

## 3. Ciri

| # | Jurang | Status |
|---|---|---|
| F1 | Pemilik tiada peringatan tarikh penting | **Ditambah**: tamat percubaan, tamat kontrak, hari jadi (dari No. KP), ulang tahun kerja |
| F2 | Tiada pandangan cuti akan datang | **Ditambah**: "Cuti 14 hari akan datang" di dashboard |
| F3 | Tuntutan tanpa bukti resit | **Ditambah**: gambar resit, pengurus boleh besarkan semasa kelulusan |
| F4 | Tiada amaran had OT (Akta Kerja: 104 jam sebulan) | **Ditambah**: di borang OT dan semasa kelulusan |
| F5 | Tersilap lulus/tolak tidak boleh diundur | **Ditambah**: butang "Batal" pada notifikasi, direkod dalam log audit |
| F6 | Tarikh tamat percubaan/kontrak tiada dalam rekod | **Ditambah**: medan baharu (lalai 3 bulan percubaan untuk pekerja baharu) |
| F7 | PWA: ikon iPhone dapat sudut hitam; tiada ajakan pasang | **Dibaiki**: ikon `apple-touch-icon` penuh, banner "Pasang" (Android/desktop) dan panduan Kongsi → Add to Home Screen (iOS) |
| F8 | Backend, log masuk berpusat, notifikasi tolak | Belum: langkah seterusnya |
| F9 | Eksport fail bank, CP39, Borang EA dalam app Flutter (ada dalam prototaip web) | Belum |
| F10 | Jadual syif / roster, HRDF, kemas kini butiran oleh pekerja | Belum |

## 4. UI/UX

| # | Penemuan | Status |
|---|---|---|
| U1 | Kad punch melimpah pada telefon sempit | **Dibaiki** (versi sebelum) |
| U2 | Log masuk tanpa pengesahan terasa seperti demo | **Dibaiki**: pad PIN dengan titik, mesej cubaan berbaki, status "Cipta PIN" dan "dikunci" pada senarai |
| U3 | Sebab butang punch kelabu tidak jelas | **Dibaiki** (versi sebelum): mesej di bawah butang |
| U4 | Tiada cara undur tindakan kelulusan | **Dibaiki**: snackbar dengan "Batal" |
| U5 | Gaji terdedah kepada orang di sebelah | **Dibaiki**: disorok secara lalai |
| U6 | Peringatan penting tersorok | **Dibaiki**: kad Peringatan di dashboard |

## 5. Ujian

- `flutter analyze`: tiada isu.
- `flutter test`: 27 ujian lulus, termasuk PIN (hash, kunci, PIN lemah), sekatan peranan, kelulusan sendiri, log audit dan undur, lokasi palsu, peringatan, dan No. KP → tarikh lahir.
- Pelayar (Chromium, saiz Pixel 7 dan iPhone 13): log masuk PIN, banner pasang iOS, notis privasi, dashboard pengurus. Kamera sebenar dan peranti Android/iOS sebenar belum diuji.

## 6. Cadangan seterusnya (ikut keutamaan)

1. **Backend (Supabase atau Firebase)**: log masuk sebenar, data berpusat, peraturan akses di pelayan (Row Level Security), storan selfie dan resit yang disulitkan. Ini menutup R1 dan membolehkan pengurus nampak punch dari semua telefon.
2. **Notifikasi tolak** bila permohonan diluluskan atau slip keluar.
3. **Liveness selfie** dan semakan Wi-Fi kedai sebagai lapisan kedua anti-penipuan.
4. **Eksport**: fail bank, CP39, Borang EA, laporan kehadiran bulanan (CSV/PDF).
5. **Polisi pengekalan data** dan CSP.

---

# Audit ke-2: fungsi, aliran dan UI/UX (21 November 2026)

## Pepijat aliran yang dibaiki

| # | Penemuan | Kesan | Pembaikan |
|---|---|---|---|
| A1 | Pengurus menekan Lulus pada permohonan sendiri: sistem menolak secara senyap tetapi skrin tunjuk "diluluskan" | Mesej palsu, permohonan tersangkut | `decide()` pulangkan sebab; butang diganti mesej "Pengurus lain perlu membuat keputusan" |
| A2 | Baki cuti tidak tolak cuti yang masih menunggu | Pekerja boleh mohon melebihi kelayakan | Baki dalam borang dan semakan store kira permohonan menunggu |
| A3 | "Set semula data demo" memadam semua data tanpa pengesahan | Kehilangan data tidak sengaja | Dialog pengesahan |
| A4 | Tiada cara menambah cuti umum, sedangkan kiraan cuti/kehadiran bergantung padanya | Hari cuti umum dikira hari bekerja / "tiada rekod" | Urus cuti umum (tarikh + nama) di Tetapan syarikat |
| A5 | Tiada cara melantik pengurus kedua | Permohonan pengurus tidak boleh diluluskan sesiapa | Suis "Pengurus (akses HR)" dalam borang pekerja; tidak boleh tarik akses sendiri |
| A6 | Penolakan tanpa sebab, pekerja tidak dimaklumkan | Pekerja keliru | Sebab wajib ditulis semasa tolak, dipapar kepada pekerja; lencana pada tab Mohon untuk keputusan baharu |
| A7 | Pengumuman tidak boleh dipadam | Maklumat lapuk kekal | Padam dengan pengesahan, direkod dalam log audit |

## Ciri tambahan

- **Tempoh khidmat:** dalam senarai pekerja (susun paling lama/paling baru), purata dan paling lama, ulang tahun kerja seterusnya, dan amaran bila kelayakan cuti di bawah minimum Akta Kerja untuk tempoh khidmat tersebut (8/12/16 hari tahunan, 14/18/22 hari sakit).
- **Gambar profil:** pekerja tukar sendiri (kamera/galeri); pengurus boleh tukar untuk sesiapa (direkod dalam log audit).
- **Payroll:** bonus, komisen, elaun tambahan dan potongan lain bagi setiap bulan (draf sahaja, dikunci selepas dimuktamadkan); slip gaji PDF; PDF ringkasan gaji dengan senarai bayaran bank dan caruman berkanun; ringkasan tahunan per pekerja untuk Borang EA (skrin + PDF).
- Getaran (haptic) bila punch berjaya.

## Ujian

38 ujian lulus (sebelum ini 29), termasuk penjanaan PDF dan semua pembaikan A1–A7.

## Masih terbuka

- Semua perkara R1–R5 dalam audit pertama (backend, liveness, CSP, pengekalan data).
- PCB untuk bonus menggunakan kaedah bulanan ringkas; kaedah saraan tambahan LHDN memberi nilai berbeza.
- Potongan gaji untuk hari tiada rekod tidak dibuat secara automatik (keputusan HR).

# Audit ke-3: logik sistem dan aliran penuh (22 November 2026)

Skop: semua logik dalam `HrStore` (sesi, PIN, cuti, kehadiran, roster, syif, gaji, PCB, job, cawangan, simpanan data) dan aliran skrin pekerja dan pengurus. Setiap pembetulan ada ujian regresi dalam `test/audit_test.dart`.

## Dibaiki

| # | Penemuan | Kesan | Keterukan | Pembetulan |
|---|---|---|---|---|
| L1 | Butang "Set semula data demo" dan "Mula syarikat baharu" di skrin log masuk boleh ditekan sesiapa tanpa PIN | Staf boleh memadam semua data syarikat sebenar | Kritikal | Butang hanya muncul semasa data demo; `resetDemo` dan `startFresh` ditolak dalam store bila data sebenar |
| L2 | Pekerja yang mula bekerja pertengahan bulan dibayar gaji sebulan penuh; yang belum mula (tarikh akan datang) juga dibayar | Terlebih bayar gaji, KWSP dan PCB salah | Tinggi | Gaji pokok dan elaun tetap dikira ikut hari kalendar bekerja (Akta Kerja, bulan tidak lengkap); slip menunjuk "Gaji pokok (15/30 hari)" |
| L3 | Pekerja yang berhenti hilang terus dari gaji; gaji akhir tidak dikira | Gaji akhir tidak dibayar | Tinggi | Medan "Hari terakhir bekerja"; gaji akhir dikira hingga tarikh itu |
| L4 | Tuntutan, OT atau cuti tanpa gaji yang diluluskan selepas bulannya dimuktamadkan tidak pernah dibayar atau dipotong | Pekerja tidak dibayar balik | Tinggi | Dibayar dalam bulan pertama yang masih terbuka (`payMonth`); pengurus dimaklumkan; batal keputusan disekat bila sudah dibayar |
| L5 | Bulan boleh dimuktamad atau dibuka semula tidak mengikut turutan | PCB bulan kemudian dikira dengan sejarah yang salah | Tinggi | Mesti ikut turutan dalam tahun yang sama; mesej menerangkan bulan mana perlu dibuka dahulu |
| L6 | Data dalam peranti yang rosak diganti senyap dengan data demo | Kehilangan data | Tinggi | Salinan data rosak disimpan dan amaran dipapar di skrin log masuk |
| L7 | Syif melepasi tengah malam (cth. 18:00–02:00) tidak boleh punch keluar selepas 12 malam; jam kerja jadi 0 | Rekod kehadiran tidak lengkap | Sederhana | Rekod semalam yang masih terbuka digunakan (hingga 16 jam); jam dan rehat dikira merentas tengah malam |
| L8 | Cuti separuh hari pagi ditanda lewat; cuti petang ditanda balik awal | Ringkasan lewat salah | Sederhana | Diambil kira dalam `isLate`, `lateMinutes` dan `isEarlyLeave` |
| L9 | Cuti bertindih hanya diberi amaran, masih boleh dihantar | Hari cuti dikira dua kali | Sederhana | Disekat di borang dan dalam store |
| L10 | Cuti tahun hadapan disemak dengan baki tahun ini | Baki salah sekitar Disember | Sederhana | Baki dikira ikut tahun tarikh cuti |
| L11 | Log masuk kekal tanpa had masa bila app dibuka semula; pekerja yang sudah berhenti kekal log masuk | Akses tanpa kebenaran pada peranti kongsi | Sederhana | Sesi tamat selepas 12 jam; pekerja tidak aktif dilog keluar |
| L12 | Pembetulan kehadiran menerima masa keluar sebelum masa masuk | Rekod tidak masuk akal | Rendah | Ditolak (kecuali syif malam) |
| L13 | Pengurus boleh menanda diri sendiri sebagai berhenti | Syarikat tanpa pengurus | Rendah | Disekat |
| L14 | Penapis cawangan boleh merujuk cawangan yang sudah dipadam selepas set semula | Senarai kosong | Rendah | Penapis dikosongkan |

## Disemak dan betul

- PIN: hash bergaram, kunci 5 cubaan, PIN lemah ditolak; tindakan pengurus disemak dalam store.
- Kelulusan: tidak boleh lulus permohonan sendiri; keputusan berganda ditolak.
- KWSP, PERKESO, SKBBK, SIP dan PCB: ikut jadual dan spesifikasi rasmi, diuji dengan contoh LHDN (audit gaji sebelum ini).
- Job: tidak boleh diubah selepas gaji bulannya dimuktamadkan.
- Cawangan: punch disemak dengan cawangan terdekat; staf dan job dipindah bila cawangan dipadam.

## Masih terbuka (perlu keputusan atau backend)

1. **Data hanya dalam peranti.** Setiap telefon ada salinan sendiri; pengurus tidak nampak punch dan permohonan dari telefon pekerja. Perlu backend (Cloudflare D1) sebelum guna sebenar.
2. **Hanya seorang pengurus**: permohonan pengurus sendiri tidak boleh diluluskan (perlu pengurus kedua, atau peraturan "pemilik lulus sendiri").
3. **Hari cuti dikira ikut hari kedai buka**, bukan roster individu (staf yang bekerja hari Jumaat ikut roster tidak ditolak cuti pada hari itu).
4. **Cuti merentas tahun** (cth. 30 Dis hingga 2 Jan) dikira dalam tahun tarikh mula.
5. **PIN 6 digit** hanya selamat dengan had cubaan; bila backend ada, semakan PIN perlu di pelayan.
