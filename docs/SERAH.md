# Serahan Amin Studio HR

## Seni bina

| Bahagian | Di mana | Catatan |
|---|---|---|
| App (web/PWA) | https://aminstudiohr.vercel.app | Dibina oleh Vercel setiap push ke `main` |
| Versi demo | https://aminstudiohr.vercel.app/?demo=1 | Data contoh, disimpan dalam peranti sahaja |
| Pangkalan data | Supabase, projek **HR amin photo** (`bxukyjkbwmzwhosmlfld`, Sydney) | Postgres + Row Level Security |
| Log masuk PIN | Edge Function `pin-login` | PIN disemak di pelayan, kunci 5 cubaan / 5 minit |
| Selfie, resit, gambar, cop | Storage bucket `files` (peribadi) | `<empId>/...` dan `company/...` |
| Sandaran harian | Storage bucket `backups` (peribadi) | Fungsi `backup`, 2:30 pagi setiap hari, simpan 35 hari |

Skema dan peraturan keselamatan: `supabase/migrations/` (jalankan mengikut nombor). Fungsi: `supabase/functions/pin-login/` dan `supabase/functions/backup/`.

Pasang semua sekali (migrasi, tetapan auth, rahsia, fungsi, jadual sandaran) ke projek baharu atau sedia ada: `supabase/deploy.sh <project-ref>` (selamat diulang; `PIN_PEPPER` sedia ada dikekalkan).

### Siapa nampak apa

- **Pengurus** (`is_admin`): semua data.
- **Pekerja**: rekod sendiri (profil, kehadiran, permohonan, slip gaji, job), nama dan cawangan rakan sekerja, tarikh cuti rakan (tanpa sebab), tetapan syarikat, roster dan pengumuman. **Tidak** boleh membaca gaji, No. KP, akaun bank atau slip orang lain.
- Masa punch disahkan pelayan (±5 minit waktu Malaysia); punch masuk tidak boleh diubah oleh pekerja.
- Pendaftaran awam Supabase dimatikan; akaun dicipta oleh fungsi `pin-login` sahaja.

### Rahsia (Supabase > Edge Functions > Secrets)

- `PIN_PEPPER`: rahsia hash PIN. **Jangan ubah** selepas digunakan (semua PIN akan jadi salah).
- `SETUP_CODE`: kod untuk mencipta syarikat semasa pangkalan data kosong. Diberi kepada pemilik secara berasingan; tidak disimpan dalam repo.
- `BACKUP_KEY`: kunci jadual sandaran (salinannya dalam Vault, `hr_backup_key`). Dijana oleh `deploy.sh`.

## Bahan serahan

- Panduan Staf: https://claude.ai/artifact/MhBBabcgERyT4y82gAjqJm
- Panduan Pengurus HR: https://claude.ai/artifact/5tBjs7wY4ZUvh84oDAAJSE
- Versi PDF (A4, untuk cetak atau WhatsApp): `docs/serahan/Panduan-Staf-Amin-HR.pdf` dan `docs/serahan/Panduan-Pengurus-Amin-HR.pdf`
- Poster cara pasang (A4, untuk dicetak dan ditampal di kedai): `docs/serahan/Poster-Pasang-Amin-HR.pdf` dan `.png` (untuk WhatsApp)

## Langkah hari pertama (bersama pemilik)

0. Sudah dimasukkan oleh pembangun: 4 staf (nama, No. KP, alamat, jawatan). Gaji dan tarikh mula belum diisi (ditanda "Isi gaji"); staf tanpa gaji tidak masuk penggajian. Staf hanya boleh cipta PIN selepas akaun pengurus wujud.
1. Buka https://aminstudiohr.vercel.app > **Sediakan syarikat**: kod persediaan, nama syarikat, nama pemilik, PIN.
2. **Profil > Tetapan syarikat**: No. SSM, alamat, telefon, emel, No. majikan KWSP/PERKESO/LHDN, tarikh gaji, cop dan tandatangan, nama penandatangan.
3. **Cawangan**: nama sebenar; di setiap kedai tekan **Guna lokasi semasa saya**.
4. **Cuti umum 2027**: cuti Islam dan Kelantan.
5. **Pekerja > Import**: salin dari Excel (Nama, Jawatan, Cawangan, Tarikh mula, Gaji, No KP, Telefon, Emel, Bank, No akaun). Kemudian di setiap profil: No. KWSP, No. cukai, kategori PCB, anak, zakat, SKBBK, **Pendapatan awal tahun 2026** (Jan–Nov dari slip lama).
6. Setiap pekerja: buka laman di telefon > Add to Home Screen > pilih nama > cipta PIN. (PIN pertama dicipta oleh sesiapa yang memilih nama itu dahulu, jadi lakukan bersama pada hari yang sama. Pengurus boleh set semula PIN di profil pekerja.)
7. Gaji Disember 2026: jalankan selari dengan cara lama; semak PCB dengan [kalkulator PCB LHDN](https://calcpcbplus.hasil.gov.my/HITS_CE/?lang=EN) sebelum bayar.

## Penyelenggaraan

- **Jadual berkanun** (`lib/statutory_tables.dart`): kemas kini bila KWSP/PERKESO/LHDN keluarkan jadual baharu (PCB setiap Januari; SKBBK 1% mulai Jun 2028).
- **Sandaran**: setiap malam 2:30 pagi (pg_cron `hr-nightly-backup`) semua jadual disalin ke `backups/YYYY-MM-DD.json.gz`; 35 hari terakhir disimpan. Pengurus: **Profil > Sandaran & eksport data** untuk muat turun sandaran, buat sandaran sekarang, atau muat turun semua data dalam Excel (Pekerja, Kehadiran, Permohonan, Gaji, Job, Roster). Gambar (selfie, resit) tidak termasuk; ia kekal dalam bucket `files`.
- **Pulih sandaran**: `python3 supabase/restore.py <project-ref> <fail.json.gz>` (tulis ganti rekod sama id) atau tambah `--replace` (kosongkan dahulu, data jadi sama tepat dengan sandaran). Perlu `SUPABASE_ACCESS_TOKEN`. PIN tidak disandarkan: jika akaun log masuk hilang, staf cipta PIN baharu. Diuji: sandaran > kosongkan > pulih menghasilkan data yang sama (checksum setiap jadual).
- **Ujian**: `flutter test` (logik). Ujian pelayan sebenar (projek mesti kosong):
  `SUPABASE_E2E=1 SETUP_CODE=<kod> flutter test test/online/sync_e2e_test.dart`

## Cuti sakit

Cuti Sakit wajib dilampirkan MC (gambar atau PDF, maksimum 4 MB), disimpan dalam bucket `files` (`<empId>/receipt/...`). Pengurus membukanya dari kad kelulusan.

## Had yang diketahui

- Punch memerlukan internet (punch luar talian tidak disimpan untuk dihantar kemudian).
- Kehadiran 3 bulan terkini dimuat ke app; bulan lebih lama masih dalam pangkalan data.
- Pekerja boleh melihat amaun komisen rakan dalam job yang sama.
- Nama pekerja aktif dipaparkan di skrin log masuk kepada sesiapa yang membuka laman.
- Permohonan pengurus sendiri perlu diluluskan pengurus lain.
