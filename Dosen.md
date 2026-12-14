# Master Plan — Fitur Role Dosen (Sistem Informasi Akademik)

> Dokumen acuan perancangan dan implementasi fitur **Role Dosen**. Mengacu pada [Rencana.md](Rencana.md) §12, [ARCHITECTURE.md](ARCHITECTURE.md) §5–9, [ERD.md](ERD.md), [Admin.md](Admin.md) + `fitur_admin/` (sisi lawan tiap modul dosen), dan kondisi kode saat ini.
> Pasangan dokumen: `Admin.md` (15 modul admin) · `Mahasiswa.md` (kosong — belum ditulis).

---

## 0. Kondisi Saat Ini (terverifikasi dari kode)

| Bagian | Status |
|---|---|
| Login NIDN → role `DOSEN` | ✅ Jalan. `AppRole.dosen` di `lib/shared/app_session.dart:28,42`, login via `lib/shared/api_client.dart` → `POST /api/v1/auth/login` |
| Shell dosen | ❌ Placeholder. `lib/shared/login/role_gate.dart:74-80` menampilkan `_RolePlaceholder` ("Kelas, nilai, dan presensi menyusul") |
| Folder `lib/dosen/` | ❌ Belum ada. Pola acuan: `lib/mahasiswa/` (shell + 5 page, baca seed admin) dan `lib/admin/` (shell + 15 page) |
| Backend dosen | ❌ Belum ada `DosenRepository`/service/route. Backend yang ada: auth, user, master, civitas, dashboard, audit, letter (`backend/sia_backend_core/lib/src/repositories/contracts.dart`, wiring di `backend/web_server/lib/app_services.dart`) |
| Skema DB dosen | ✅ Lengkap. `dosen`, `kelas_dosen(pengampu_utama)`, `jadwal_kelas`, `krs` (+kolom PA, migration 010), `nilai` via `id_krs` (+`bobot_nilai`, 010), `presensi`/`rekap_presensi` (+`DISPENSASI`, `id_dosen_pengajar`, 010), `bimbingan_akademik` (010). View: `v_beban_dosen`, `v_krs_detail`, `v_rekap_presensi_mhs`, `v_khs` (021). Trigger kunci nilai final: `kunci_nilai()` (020) |
| RLS dosen | ⚠️ Ada (`022_rls.sql`, hardening `024`), tapi 3 celah — lihat §7 |
| Logika nilai/presensi/asuhan | ✅ Sudah ada di sisi admin, **pakai ulang, jangan salin**: `lib/admin/models/grading.dart` (`convertScore`, `weightedFinal`), `lib/admin/rules/grade_scale.dart` (satu-satunya tabel bobot), `lib/admin/models/attendance.dart` (`evaluateUas`), `lib/admin/models/advising.dart` (`spLevel`, `bypassEligible`), ambang di `lib/admin/rules/admin_thresholds.dart` (75%, BKD 12–16, asuhan >45, IPK <2.0) |
| Routing | ⚠️ Tidak ada GoRouter/Riverpod di `pubspec.yaml` (arsitektur dokumen ≠ kode). Shell nyata = indeks halaman seperti `MahasiswaShell`/`AdminShell`. Planning ini mengikuti kode nyata, bukan dokumen aspiratif |

**Keputusan fondasi planning ini:**

1. Ikuti pola `MahasiswaShell` (bukan `AdminShell`): 5 destinasi, `IndexedStack`, lebar ≥1024 panel samping / 600–1023 `NavigationRail` / <600 `NavigationBar`.
2. **Tanpa seed-first untuk fitur tulis.** Mahasiswa boleh seed-only karena read-only; dosen menulis (presensi, nilai, approval) — data seed hilang saat restart dan approval palsu menyesatkan. Urutan: backend kontrak → service → route → UI. Seed hanya untuk tampilan read-only bila backend belum siap (dashboard/jadwal).
3. Satu identitas, dua kapasitas (lihat §1) — jangan buat role baru `DOSEN_WALI`; PA adalah relasi (`mahasiswa.id_dosen_wali`), bukan role.
4. `AppSession.npm` saat ini menampung NIDN untuk dosen. Tambah alias `identifier`/`nidn` getter di `app_session.dart` tanpa rename field (hindari pecah pemakainya), biar kode dosen tidak membaca `.npm`.

---

## 1. Gambaran Umum & Batas Kewenangan

Dosen punya **dua kapasitas berbeda** yang tidak selalu melekat pada orang yang sama:

| Kapasitas | Sumber relasi | Haknya |
|---|---|---|
| **Pengampu kelas** | `kelas_dosen` (`pengampu_utama` = utama / co-dosen) | Kelola presensi & nilai **hanya kelas yang diampu** |
| **Dosen Wali / PA** | `mahasiswa.id_dosen_wali = nidn` | Setujui/tolak KRS mahasiswa asuhan, bimbingan akademik |

### Boleh (inti role dosen — Rencana §12)

1. Melihat kelas yang diampu + jadwal mengajarnya per periode.
2. Melihat peserta KRS aktif per kelas.
3. Mencatat & mengubah presensi per pertemuan.
4. Input komponen nilai (tugas/UTS/UAS) dan memfinalisasi nilai kelas yang diampu.
5. Sebagai PA: approve/reject KRS asuhan, mencatat bimbingan.

### Tidak boleh (domain admin — jangan dibuat di modul dosen)

- CRUD master (prodi, kurikulum, MK, ruangan, periode), CRUD user/role, plotting kelas/jadwal, buka periode KRS.
- Unlock nilai yang sudah final sendiri → **ajukan ke admin** (`fn_admin_unlock_class_grades`, 020; admin yang memicu, dosen tidak punya endpoint unlock).
- Force-add/drop KRS mahasiswa (`fn_admin_force_add_krs` adalah wewenang admin).
- Membaca kelas di luar ampuannya / mahasiswa di luar asuhannya (ditegakkan RLS, bukan hanya sembunyi tombol).

### Keputusan terbuka (harus diputus sebelum F4)

| Keputusan | Rekomendasi | Alasan |
|---|---|---|
| Co-dosen boleh finalisasi nilai? | **Tidak.** Co input komponen, pengampu utama finalisasi | RLS saat ini menyamakan semua `kelas_dosen` (`022:178-205`) — perlu policy/service check `pengampu_utama` bila rekomendasi ini diambil |
| Bobot komponen nilai per MK | Default Tugas 20 / UTS 30 / UAS 50, total wajib 100% (`weightedFinal` sudah menolak ≠100) | Konsisten `fitur_admin/08 §3.2`; presensi bukan komponen nilai di skema `nilai` saat ini (hanya uts/uas/tugas) — jangan tambah komponen tanpa migration |
| Siapa approve KRS: PA atau pengampu? | **PA** (`id_dosen_wali`) | UI mahasiswa sudah menulis "menunggu persetujuan dosen wali"; RLS `krs_update_pa` saat ini salah alamat (§7.1) |

---

## 2. Siklus Semester dari Sisi Dosen

```mermaid
flowchart TD
    A[Admin: periode aktif + plotting kelas_dosen] --> B[Dosen: cek kelas & jadwal ampuan]
    B --> C[Mahasiswa: isi KRS → MENUNGGU_APPROVAL]
    C --> D{PA: setujui / tolak + catatan}
    D -->|ditolak| C
    D -->|disetujui → AKTIF| E[Dosen pengampu: presensi tiap pertemuan]
    E --> F[Dosen: input nilai komponen]
    F --> G{Dosen utama: finalisasi}
    G -->|sudah_final| H[Mahasiswa lihat nilai/KHS, Admin monitoring]
    G -->|salah input| I[Pengajuan unlock → Admin]
    I -->|disetujui admin| F
    J[PA: bimbingan + pantau SP/IPK asuhan] -.-> D
    J -.-> E
```

---

## 3. Matriks Akses (ringkas)

✅ = boleh · 👁 = lihat saja · ❌ = ditolak RLS/service · (A)=admin · (M)=mahasiswa

| Entitas / aksi | Dosen utama | Co-dosen | Dosen non-pengampu | PA (asuhan) | Admin (A) |
|---|---|---|---|---|---|
| Kelas & jadwal ampuan | 👁 | 👁 | ❌ | ❌ | ✅ CRUD |
| Peserta kelas (KRS AKTIF) | 👁 | 👁 | ❌ | ❌ | ✅ |
| Presensi pertemuan + rekap | ✅ tulis | ✅ tulis | ❌ | ❌ | ✅ monitor |
| Nilai komponen | ✅ | ✅ | ❌ | ❌ | 👁 monitor |
| Finalisasi nilai | ✅ | ❌ (rekomendasi §1) | ❌ | ❌ | 👁 (+unlock) |
| Approval KRS | ❌ | ❌ | ❌ | ✅ asuhan saja | ✅ override |
| Bimbingan akademik | — | — | ❌ | ✅ tulis miliknya | 👁 |
| Master data & user | ❌ | ❌ | ❌ | ❌ | ✅ |

RLS yang sudah menutup sebagian besar: `nilai_insert/update_dosen`, `presensi_*`, `rekap_*` (hanya pengampu kelas), `bimbingan_dosen_write` (hanya miliknya). Sisa celah di §7.

---

## 4. Matriks Fitur & Prioritas

Pola penomoran mengikuti `Admin.md`. **P0** = perkuliahan dasar jalan (presensi, nilai, approval) · **P1** = pengawasan/bimbingan · **P2** = opsional, jangan dibangun tanpa kebutuhan nyata. Spesifikasi rinci per modul ada di [`fitur_dosen/`](fitur_dosen/) (pola sama dengan `fitur_admin/`).

| No | Modul | Isi inti | Prioritas | Tabel/relasi | Lawan di admin | Spec |
|---|---|---|---|---|---|---|
| 01 | Dashboard dosen | Kartu: kelas diampu, pertemuan berjalan vs target 16, kelas belum final nilai, antrean approval PA; jadwal mengajar minggu ini; peringatan deadline finalisasi (H-7/H-3) | **P0** | `kelas_dosen`, `presensi`, `nilai`, `krs` | 01 | [01](fitur_dosen/01_dashboard_dosen.md) |
| 02 | Kelas & jadwal mengajar | Daftar kelas ampuan per periode aktif (+riwayat read-only), peserta per kelas, jadwal mingguan (hari/jam/ruangan), beban SKS | **P0** | `kelas_dosen`, `jadwal_kelas`, `krs`, view `v_beban_dosen` | 06 | [02](fitur_dosen/02_kelas_dan_jadwal_mengajar.md) |
| 03 | Presensi perkuliahan | Buat pertemuan (pertemuan_ke, tanggal, topik, metode, dosen pengajar pengganti), catat per mahasiswa HADIR/IZIN/SAKIT/ALPHA/DISPENSASI, rekap & skrining <75% | **P0** | `presensi`, `rekap_presensi` | 09 | [03](fitur_dosen/03_presensi_perkuliahan.md) |
| 04 | Nilai & finalisasi | Input tugas/UTS/UAS per peserta, NA otomatis + konversi huruf, status draft/final, finalisasi kelas (utama), lihat distribusi kelas | **P0** | `nilai` (via `id_krs`), `krs` | 08 | [04](fitur_dosen/04_nilai_dan_finalisasi.md) |
| 05 | Dosen wali — approval KRS | Antrean `MENUNGGU_APPROVAL` mahasiswa asuhan, setujui (`disetujui_oleh_pa`, `disetujui_pada`) / tolak + `catatan_pa`, cek SKS & bentrok sebelum setuju | **P0** | `krs`, `mahasiswa.id_dosen_wali` | 11 (+07) | [05](fitur_dosen/05_dosen_wali_persetujuan_krs.md) |
| 06 | Bimbingan akademik | Catatan konsultasi per mahasiswa asuhan (topik, catatan, rekomendasi), penanda SP-1/2/3 dari riwayat IPS | **P1** | `bimbingan_akademik` | 11 | [06](fitur_dosen/06_bimbingan_akademik.md) |
| 07 | Profil & beban mengajar | Profil dosen (nama, gelar, prodi, status), total SKS ampuan vs rentang BKD 12–16, jumlah mahasiswa asuhan (peringatan >45) | **P1** | `dosen`, view `v_beban_dosen` | 05 | [07](fitur_dosen/07_profil_dan_beban_mengajar.md) |
| 08 | Pantauan mahasiswa | Per kelas/asuhan: kehadiran <75%, IPS <2.0 berisiko (ambang existing), distribusi nilai per kelas | **P1** | `v_rekap_presensi_mhs`, `v_khs` | 08, 09 | [08](fitur_dosen/08_pantauan_mahasiswa.md) |
| 09 | Cetak rekap kelas | Daftar nilai/presensi kelas per periode (PDF — paket `pdf` sudah ada di `pubspec.yaml`) | **P2** | turunan 02–04 | 08, 10 | [09](fitur_dosen/09_cetak_rekap_kelas.md) |
| 10 | Pengajuan unlock nilai | Form alasan perbaikan → tampil status pengajuan; eksekusi tetap admin | **P2** | `log_aktivitas` (usulan aksi di §6) | 08 | [10](fitur_dosen/10_pengajuan_unlock_nilai.md) |

> **Di luar scope (sengaja):** LMS/materi kuliah, chat/pesan, pengumuman broadcast, penjadwalan & deteksi bentrok (domain admin 06), presensi mandiri mahasiswa (self-check-in/QR), tanda tangan digital. Skema DB tidak punya tabelnya — jangan fabrikasi.

---

## 5. Navigasi & Struktur File

### 5.1 Shell dosen (mengikuti pola `MahasiswaShell`)

```
lib/dosen/
├── dosen_shell.dart                 ← ganti _RolePlaceholder di role_gate.dart:74
├── models/
│   └── dosen_data.dart              ← view turun dari admin seed (F1) → DTO API (F2+)
├── pages/
│   ├── dosen_home_page.dart         ← 01 dashboard
│   ├── dosen_kelas_page.dart        ← 02 kelas, peserta, jadwal
│   ├── dosen_presensi_page.dart     ← 03
│   ├── dosen_nilai_page.dart        ← 04
│   └── dosen_wali_page.dart         ← 05 + 06 (tab: Approval | Bimbingan | Asuhan)
└── widgets/                         ← hanya jika tidak cukup pakai lib/admin/widgets + shared
```

Wiring: `role_gate.dart` case `AppRole.dosen` → `DosenShell(nidn: session.npm /* alias */, nama: session.displayName, apiClient, onLogout)`. Shell menerima `apiClient` (mahasiswa shell tidak — dosen butuh untuk endpoint tulis §6).

Destinasi (5, urutan mobile): **Beranda · Kelas · Presensi · Nilai · Wali**. Halaman Wali selalu tampil; bukan-PA → empty state "Anda tidak memiliki mahasiswa asuhan" (jangan sembunyikan diam-diam).

Profil (07) = halaman akun di header/avatar, bukan destinasi utama.

### 5.2 Backend (mengikuti pola yang ada)

```
backend/sia_backend_core/lib/src/
├── models/dosen.dart                ← KelasAmpuan, PesertaKelas, PresensiInput, NilaiInput, ApprovalInput, BimbinganInput, DosenDashboard
├── repositories/contracts.dart      ← + DosenRepository (abstract interface)
└── services/dosen_service.dart      ← DosenService: cek pengampu/PA/utama DI SINI, bukan di widget

backend/sia_backend_postgres/lib/src/postgres_backend.dart   ← implement DosenRepository
backend/sia_backend_supabase/lib/src/supabase_backend.dart   ← implement DosenRepository (wajib dua-duanya, pola app_services.dart)

backend/web_server/routes/api/v1/dosen/
├── index.dart                       ← GET /dosen/dashboard
├── kelas/index.dart                 ← GET /dosen/kelas?periode=
├── kelas/[id]/peserta.dart          ← GET peserta KRS AKTIF
├── kelas/[id]/jadwal.dart           ← GET jadwal mingguan
├── presensi/index.dart              ← POST buat pertemuan
├── presensi/[id]/rekap.dart         ← PUT catat kehadiran batch
├── nilai/index.dart                 ← PUT upsert komponen (batch per kelas)
├── nilai/finalisasi.dart            ← POST finalisasi (utama saja)
├── wali/krs.dart                    ← GET antrean · POST setujui/tolak
└── wali/bimbingan.dart              ← GET/POST bimbingan_akademik
```

Service adalah garis pertahanan kedua setelah RLS: setiap method menerima NIDN aktor dari JWT (`/auth/me` sudah mengembalikan user+roles) dan menolak bila aktor bukan pengampu kelas / bukan PA mahasiswa tersebut. RLS tetap final (§7).

---

## 6. Aturan Bisnis per Modul

### 03 Presensi

- Satu baris `presensi` per `(id_kelas, pertemuan_ke)` unik (baseline). `pertemuan_ke` berikutnya = max+1, tidak bisa diisi manual lompat.
- Catat untuk **semua** KRS AKTIF kelas itu; status ∈ HADIR/IZIN/SAKIT/ALPHA/DISPENSASI (constraint 010). DISPENSASI hanya lewat persetujuan admin (`fn_admin_grant_attendance_dispensation`, 020) — dosen tidak set sendiri.
- `id_dosen_pengajar` (010) untuk kuliah pengganti; default pengampu kelas.
- Skrining reuse `evaluateUas()` admin (ambang 75% di `AdminThresholds.uasMinPct`) — jangan duplikasi rumus di modul dosen.
- Audit: `DOSEN_CATAT_PRESENSI`, `DOSEN_UBAH_PRESENSI` (ERD §3.19).

### 04 Nilai

- Komponen yang ada di skema: `nilai_tugas`, `nilai_uts`, `nilai_uas` (0–100, CHECK baseline) → NA via `weightedFinal` (bobot total harus 100%) → huruf via `convertScore`/`gradeBobot` → simpan `nilai_akhir`, `huruf_nilai`, `bobot_nilai` (010).
- Relasi kanonis: **`nilai.id_krs`** (baseline). Abaikan contoh SQL di `fitur_admin/08` yang memakai `nilai.id_kelas/id_mahasiswa` — itu sketsa spec, bukan skema live. Join selalu `nilai → krs → kelas`.
- Draft bebas diubah; finalisasi set `sudah_final=true`, `disubmit_pada=now()`. Trigger `kunci_nilai()` (020) menolak perubahan setelah final — UI tampilkan read-only, jangan andalkan tombol disabled.
- Finalisasi per kelas: semua peserta ber-KRS AKTIF harus punya komponen lengkap, kecuali ditandai eksplisit. Empty state mahasiswa tanpa nilai tetap tampil (sudah pola mahasiswa).
- Audit: `DOSEN_INPUT_NILAI`, `DOSEN_FINALISASI_NILAI`.

### 05 Approval KRS (PA)

- Antrean = KRS asuhan berstatus `MENUNGGU_APPROVAL` pada periode aktif.
- Sebelum setujui, tampilkan total SKS + validasi bentrok memakai logika admin yang ada (`lib/admin/models/krs.dart`, rules KRS admin) — reuse, bukan tulis ulang. Setujui → `AKTIF` + `disetujui_oleh_pa=true`, `disetujui_oleh`, `disetujui_pada`. Tolak → `BATAL` + `catatan_pa` wajib (mahasiswa membaca alasan di halaman KRS).
- **Prasyarat F5: perbaiki RLS §7.1 dulu**, kalau tidak PA asli ditolak DB dan pengampu sembarang bisa approve.
- Audit (usulan, belum ada di ERD): `DOSEN_SETUJUI_KRS`, `DOSEN_TOLAK_KRS`, `DOSEN_BUAT_BIMBINGAN`.

### 01/02/06/07/08 (read-side)

- Default periode = `periode_akademik.aktif`; periode lain read-only (presensi/nilai terkunci tampil, tidak bisa edit).
- Beban mengajar & asuhan dari `v_beban_dosen` + ambang existing (BKD 12–16, asuhan >45) — tampilkan sebagai info, bukan error blocking.
- Level SP dari `spLevel()` di `advising.dart` (riwayat IPS + semester + total SKS + proposal) — PA melihat, admin yang menindaklanjuti secara administratif.

---

## 7. Gap & Risiko yang Harus Ditutup (urutan penting)

1. **RLS approval PA salah alamat — blocker F5.**
   `krs_update_pa` (`022_rls.sql:146-156`) mengecek `kelas_dosen` pengampu kelas, bukan `mahasiswa.id_dosen_wali`. Akibat: PA asli yang bukan pengampu MK itu tidak bisa approve; dosen pengampu mana pun bisa approve KRS mahasiswa yang bukan asuhannya. Perbaiki: EXISTS mahasiswa dengan `id_dosen_wali = fn_current_dosen_nidn()` dan `id_mahasiswa = krs.id_mahasiswa`. Migration baru (jangan edit 022 yang sudah jalan), pola `024_rls_hardening.sql`.
2. **Finalisasi tidak dibedakan utama vs co-dosen.**
   Policy nilai di `022:178-205` memberi write ke semua `kelas_dosen`. Jika keputusan §1 = utama-saja yang finalisasi, tambah cek `pengampu_utama` di service (F4) dan pertimbangkan policy terpisah. Keputusan dicatat sebelum coding F4.
3. **`kunci_terbuka_hingga` tidak ada di DB.**
   Disebut spec `fitur_admin/08` (unlock 48 jam + auto-relock), tapi tidak ada migration yang membuatnya dan tidak ada cron. Modul 10 (unlock) **tidak bisa dibangun** sebelum kolom + mekanisme relock ada — karena itu P2. Fungsi live `fn_admin_unlock_class_grades` (020) hanya set `sudah_final=false`.
4. **`dosen_select` & `kelas_dosen_select` masih `USING (true)`** (`022:98-112`, sebagian mungkin sudah di-hardening di 024 — verifikasi saat F1). Dosen bisa membaca semua dosen/penugasan. Ketatnya P1: dosen hanya profilnya sendiri + pengampu sekelas.
5. **`AppSession.npm` untuk NIDN** — naming menyesatkan di semua kode dosen baru. Alias getter (§0.4), jangan rename.
6. **Backend dua implementasi.** `app_services.dart` memilih Supabase/Postgres dari env; `DosenRepository` wajib diimplementasikan di keduanya atau salah satu mode runtime rusak diam-diam. Test keduanya (pola `postgres_backend_test.dart`/`supabase_backend_test.dart`).
7. **Tidak ada queue/notifikasi.** Approval PA & deadline finalisasi hanya terlihat saat dosen membuka app. Notifikasi push/email di luar scope — dashboard F1 adalah kompensasinya.
8. **Arsip dokumen ≠ kode.** `ARCHITECTURE.md`/`Rencana.md` masih menyebut GoRouter/Riverpod/package layout `frontend/`+`sia_backend_core` — jangan jadikan acuan struktur file; acuan struktur = `lib/admin`, `lib/mahasiswa`, `backend/` yang nyata.

---

## 8. Fase Implementasi (checklist + kriteria selesai)

| Fase | Isi | Selesai bila |
|---|---|---|
| **F1 — Shell + read-only** | `lib/dosen/` shell 5 destinasi, `role_gate` case dosen → `DosenShell`, halaman 01+02+07 baca seed admin (`scheduling_seed`, `civitas_seed`) via `dosen_data.dart`; tes widget pola `mahasiswa_role_test.dart` | Login NIDN masuk shell dosen (placeholder hilang); dashboard tampil kelas ampuan dari seed yang sama dengan layar admin; `flutter analyze` bersih |
| **F2 — Backend read** | `DosenRepository` + `DosenService` (read) + route dashboard/kelas/peserta/jadwal, implementasi Postgres lalu Supabase, wiring `app_services.dart` | `GET /api/v1/dosen/kelas` mengembalikan hanya kelas aktor; dosen lain → 403 dari service dan/atau kosong dari RLS; service test hijau |
| **F3 — Presensi tulis (03)** | Backend buat pertemuan + catat batch; UI daftar pertemuan → form kehadiran massal; skrining 75% reuse `evaluateUas` | Dosen catat pertemuan, mahasiswa (jalur API) melihatnya; non-pengampu ditolak; audit `DOSEN_CATAT_PRESENSI` tercatat |
| **F4 — Nilai (04)** | Backend upsert komponen + hitung NA/huruf server-side (service memanggil konversi yang sama, jangan percaya huruf dari klien), finalisasi utama; UI grid nilai per kelas | Input via API tersimpan; final → trigger DB menolak edit; tampil di sisi mahasiswa; log `DOSEN_FINALISASI_NILAI` |
| **F5 — Wali (05+06)** | Migration perbaikan RLS PA (§7.1) → endpoint antrean/setujui/tolak + bimbingan; UI tab Wali | PA approve KRS asuhan; pengampu non-PA ditolak DB; mahasiswa melihat status/alasan; tanpa antrean → empty state jelas |
| **F6 — Penguatan** | Pantauan 08, cetak rekap P2 (09) bila diminta, pengajuan unlock (10) hanya bila §7.3 selesai, tightening RLS §7.4, test shell+service+route | Checklist §3 terverifikasi per sel; tidak ada endpoint dosen yang bisa diakses role mahasiswa |

Urutan F2 sebelum F3–F5 disengaja: kontrak repository/service yang sama dipakai endpoint tulis berikutnya, dan authz terpusat di satu service bukan tersebar di route.

**Estimasi kasar:** F1 kecil (1 shell + 3 page read) · F2–F4 sedang (pola sama berulang) · F5 kecil-sedang + 1 migration · F6 opsional bertahap.

---

## 9. Referensi Silang

| Kebutuhan | File |
|---|---|
| Placeholder yang diganti | `lib/shared/login/role_gate.dart:74-80` |
| Pola shell | `lib/mahasiswa/mahasiswa_shell.dart`, `lib/admin/admin_shell.dart` |
| Pola data read-only (F1) | `lib/mahasiswa/models/mahasiswa_data.dart` (join dari `lib/admin/models/*_seed.dart`) |
| Konversi & bobot nilai | `lib/admin/models/grading.dart`, `lib/admin/rules/grade_scale.dart` |
| Presensi & kelayakan UAS | `lib/admin/models/attendance.dart` |
| SP & bypass PA | `lib/admin/models/advising.dart`, `lib/admin/pages/advisor_page.dart` |
| Ambang kebijakan | `lib/admin/rules/admin_thresholds.dart` |
| Kontrak backend | `backend/sia_backend_core/lib/src/repositories/contracts.dart` |
| Skema & RLS | `database/migrations/000_baseline.sql`, `010_spec_additive.sql`, `020_functions.sql`, `021_views.sql`, `022_rls.sql`, `024_rls_hardening.sql` |
| Spec sisi admin | `fitur_admin/06` (kelas), `07` (KRS), `08` (nilai), `09` (presensi), `11` (dosen wali) |
