# 01 — Dashboard Dosen

> Beranda dosen: ringkasan kelas ampuan, progres presensi & nilai, antrean approval PA, dan jadwal mengajar minggu ini. Pasangan sisi-dosen dari `fitur_admin/01`; data agregatnya **hanya milik dosen yang login**.

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Kartu ringkasan pribadi**: jumlah kelas diampu periode aktif, total SKS mengajar, mahasiswa asuhan (bila PA).
2. **Progres semester per kelas**: pertemuan berjalan vs target 16, keterisian nilai, status finalisasi.
3. **Antrean tindakan (task queue)**: approval KRS asuhan yang menunggu, kelas belum finalisasi nilai mendekati deadline.
4. **Jadwal minggu ini**: slot mengajar dari `jadwal_kelas` kelas ampuan.
5. **Peringatan**: kehadiran mahasiswa <75%, IPS asuhan <2.0 berisiko.

Di luar scope: statistik kampus/prodi (domain admin 01), pengumuman broadcast, notifikasi push/email.

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Dashboard Dosen (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────┐
│ SIAKAD — Dosen                    [🔍 Cari kelas…]        [Akun ▾] [Keluar]  │
├──────────────────────────────────────────────────────────────────────────────┤
│ Halo, Dr. Aris Munandar — Ganjil 2025/2026 ● AKTIF                            │
├──────────────┬──────────────┬──────────────┬─────────────────────────────────┤
│ Kelas Diampu │ SKS Mengajar │ Asuhan (PA)  │ Antrean Approval                │
│ 4 kelas      │ 12 SKS       │ 38 mahasiswa │ 3 KRS menunggu ── [Tinjau →]    │
├──────────────────────────────────────────────────────────────────────────────┤
│ Kelas Saya (periode aktif)                                                   │
│ ┌────────────┬──────────────┬────────────┬────────────┬────────────────────┐ │
│ │ Kelas      │ Peserta      │ Presensi   │ Nilai      │ Aksi               │ │
│ │ TI101-A    │ 40           │ 12/16      │ Draft 60%  │ [Presensi] [Nilai] │ │
│ │ TI202-B    │ 38           │ 14/16      │ ● FINAL    │ [Presensi] [Nilai] │ │
│ └────────────┴──────────────┴────────────┴────────────┴────────────────────┘ │
├──────────────────────────────────────────────────────────────────────────────┤
│ Jadwal Minggu Ini:  Sen 07:00 TI101-A (R.201) · Rab 09:00 TI202-B (Lab-2)    │
│ ⚠ Deadline finalisasi nilai: 28 Jan 2026 (5 hari lagi) — 2 kelas belum final │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Navigasi bawah 5 tab (Beranda · Kelas · Presensi · Nilai · Wali). Beranda = kartu KPI bertumpuk 1 kolom + daftar tindakan tertunda.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Sumber Data (semua difilter NIDN aktor)
| Widget | Sumber | Catatan |
|---|---|---|
| Kelas diampu, SKS | `kelas_dosen` join `kelas`+`mata_kuliah` periode aktif | view `v_beban_dosen` (021) untuk total SKS |
| Progres presensi | hitung `presensi` per kelas vs `AdminThresholds.meetingsTarget` (16) | jangan hardcode 16 di page |
| Status nilai | agregat `nilai.sudah_final` per kelas via `krs.id_kelas` | final = semua peserta final |
| Antrean approval | `krs` status `MENUNGGU_APPROVAL` + mahasiswa asuhan aktor | hanya tampil bila aktor adalah PA |
| Peringatan | reuse ambang `AdminThresholds` (75%, IPS `atRiskIps` 2.0, reminder H-7/H-3) | satu sumber ambang, jangan literal baru |

### 3.2 Aturan Tampil
1. Periode default = `periode_akademik.aktif = true`. Ganti periode → semua kartu ikut; mode tulis nonaktif (fitur 03/04/05).
2. Bukan PA → kartu asuhan & antrean approval disembunyikan (empty state di halaman Wali, bukan di dashboard).
3. Tidak punya kelas periode ini → empty state "Belum ada kelas diampu semester ini. Hubungi admin bila plotting belum masuk." + tetap tampil jadwal kosong. Jangan tampilkan kelas dosen lain.

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint: `GET /api/v1/dosen/dashboard` (`DosenService.dashboard(nidn)`, §5.2 Dosen.md). Service menghitung agregat dari repository, bukan UI.

```dart
// lib/dosen/models/dosen_data.dart — bentuk widget dashboard (F1: dari seed; F2+: DTO API)
class DosenDashboard {
  final int kelasDiampu;
  final int totalSks;
  final int jumlahAsuhan;          // 0 bila bukan PA
  final int antreanApproval;       // KRS MENUNGGU_APPROVAL asuhan
  final List<KelasProgres> kelas;  // pertemuan berjalan, % nilai terisi, final?
  final List<JadwalSlot> mingguIni;
}
```

---

## 5. Skema Data & Kueri Terkait

Tidak ada tabel baru. Kueri inti (Postgres; Supabase/PostgREST ekuivalen):

```sql
-- Kelas ampuan periode aktif milik aktor
SELECT k.id, k.kode, mk.nama, mk.sks, kd.pengampu_utama,
       (SELECT COUNT(*) FROM presensi p WHERE p.id_kelas = k.id) AS pertemuan_berjalan,
       (SELECT COUNT(*) FROM krs r WHERE r.id_kelas = k.id AND r.status = 'AKTIF') AS peserta
FROM kelas_dosen kd
JOIN kelas k ON k.id = kd.id_kelas
JOIN mata_kuliah mk ON mk.id = k.id_mata_kuliah
JOIN periode_akademik pa ON pa.id = k.id_periode_akademik AND pa.aktif
WHERE kd.id_dosen = :nidn_aktor;
```

---

## 6. Struktur Log Aktivitas

Dashboard read-only — **tidak ada `log_aktivitas`**. Tindakan dari kartu (buka presensi/nilai/approval) tercatat di modul tujuan.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Dosen baru, belum diploting admin | Empty state jelas (§3.2.3), bukan error/blank |
| Periode aktif berganti di tengah sesi | Muat ulang dashboard; halaman tulis menolak submit ke periode nonaktif |
| Kelas tanpa peserta | Progres tampil 0, CTA presensi/nilai dinonaktifkan dengan alasan |
| Deadline finalisasi lewat | Kartu berubah jadi peringatan telat; nilai tetap bisa difinalisasi sampai admin mengunci periode (domain admin) |
