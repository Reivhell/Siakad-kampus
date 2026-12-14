# 02 — Kelas & Jadwal Mengajar (Sisi Dosen)

> Daftar kelas yang diampu dosen, peserta per kelas, dan jadwal mingguan mengajar. **Read-only**: pembukaan kelas, plotting `kelas_dosen`, dan alokasi ruang adalah domain admin (`fitur_admin/06`) — dosen hanya menerima hasil plotting.

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Daftar kelas ampuan** per periode (aktif default; riwayat read-only).
2. **Detail kelas**: mata kuliah, SKS, kapasitas vs peserta KRS AKTIF, rekan pengampu (utama/co).
3. **Peserta kelas**: mahasiswa ber-KRS AKTIF (NPM, nama, prodi) — dasar layar presensi (03) & nilai (04).
4. **Jadwal mingguan**: slot `jadwal_kelas` kelas ampuan (hari, jam, ruangan) untuk minggu berjalan.
5. **Beban mengajar ringkas**: total SKS ampuan vs rentang BKD 12–16 (detail di 07).

Di luar scope: minta pindah kelas/ruang (ajukan ke admin), ubah kapasitas, lihat kelas dosen lain.

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Daftar Kelas (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Kelas Saya                       Periode: [Ganjil 2025/2026 ● AKTIF ▾]       │
├──────────┬────────────────────────┬────┬────────┬──────────┬─────────────────┤
│ Kode     │ Mata Kuliah            │ SKS│Peserta │ Peran    │ Aksi            │
│ TI101-A  │ Algoritma & Pemrog. I  │ 3  │ 40/40  │ Utama    │ [Peserta][Nilai]│
│ TI202-B  │ Basis Data             │ 3  │ 35/40  │ Co-dosen │ [Peserta][Nilai]│
├──────────┴────────────────────────┴────┴────────┴──────────┴─────────────────┤
│ Detail TI101-A: Sen 07:00–09:30 R.201 · Rab 07:00–09:30 R.201 · Utama: Anda  │
│ Peserta: 2410010034 Aditya Pratama (TI) · 2410010050 Sari W. (TI) · …        │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Kartu per kelas (kode + nama + badge peran), ketuk → detail berisi tab Peserta | Jadwal. Jadwal minggu ini otomatis teratas.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Kelas Dosen (`kelas` + `kelas_dosen`)
1. Hanya kelas dengan `kelas_dosen.id_dosen = NIDN aktor`. Utama vs co-dosen tampil sebagai badge — menentukan hak finalisasi di 04.
2. Peserta = KRS `status = 'AKTIF'` pada kelas itu. KRS `DRAFT`/`MENUNGGU_APPROVAL`/`BATAL` tidak muncul (belum sah peserta).
3. Kapasitas dari `kelas.kapasitas`; keterisian dari `jumlah_terdaftar`/hitung KRS AKTIF — tampilkan keduanya bila berbeda (indikasi counter belum sinkron, domain admin/trigger).

### 3.2 Jadwal (`jadwal_kelas` + `ruangan`)
1. Satu kelas boleh banyak slot (mis. teori + praktikum). Urut: hari 1–7 (Sen–Min) lalu `jam_mulai`.
2. Ruangan boleh kosong (`id_ruangan` nullable di baseline) → tampil "Ruangan belum ditentukan", bukan crash.
3. Bentrok jadwal **sudah dicegah admin** saat plotting (`fn_validate_schedule_conflict`, 020); layar ini read-only, cukup tampilkan peringatan bila tumpang-tindih terdeteksi pada data lama.

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint (Dosen.md §5.2): `GET /api/v1/dosen/kelas?periode=` · `GET /dosen/kelas/:id/peserta` · `GET /dosen/kelas/:id/jadwal`. Service wajib cek keanggotaan `kelas_dosen` sebelum mengembalikan peserta/jadwal.

```dart
// lib/dosen/models/dosen_data.dart — reuse model admin, jangan definisikan ulang
// KelasKuliah (lib/admin/models/scheduling.dart), JadwalSlot + Ruangan (master_data)
// Filter kelas ampuan: kelas.where((k) => k.dosenIds.contains(nidn))
```

---

## 5. Skema Data & Kueri Terkait

```sql
-- Peserta sah sebuah kelas ampuan (aktor harus ada di kelas_dosen)
SELECT m.npm, m.nama_lengkap, ps.kode AS prodi, r.id AS id_krs
FROM krs r
JOIN mahasiswa m ON m.npm = r.id_mahasiswa
JOIN program_studi ps ON ps.id = m.id_program_studi
WHERE r.id_kelas = :id_kelas AND r.status = 'AKTIF'
ORDER BY m.nama_lengkap;
-- RLS pendukung: krs_select mengizinkan pengampu kelas (022:124-134)
```

---

## 6. Struktur Log Aktivitas

Read-only — tidak menulis `log_aktivitas`.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Kelas diampu tapi belum ada peserta (KRS belum disetujui) | Peserta kosong + keterangan periode KRS; CTA presensi/nilai nonaktif |
| Dosen diploting tengah semester | Kelas muncul mulai periode itu; presensi pertemuan sebelumnya tidak dibuatkan retroaktif |
| Co-dosen/utama berhenti mengampu (row `kelas_dosen` dihapus admin) | Kelas hilang dari daftar; RLS/service menolak akses lanjutan |
| Riwayat periode lalu | Read-only penuh; tombol tulis tidak dirender |
