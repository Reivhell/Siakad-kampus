# 07 — Profil & Beban Mengajar

> Halaman profil dosen (akun) dan ringkasan beban mengajar/asuhan terhadap ambang kebijakan. Data diisi admin (`fitur_admin/02, 05`); dosen membaca dan hanya mengubah data kontak miliknya.

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Profil**: nama, gelar akademik, NIDN, program studi asal (homebase), jenis kelamin, tanggal lahir, status dosen.
2. **Beban mengajar**: total SKS peranan per periode vs rentang BKD 12–16 SKS.
3. **Beban asuhan**: jumlah mahasiswa asuhan vs peringatan >45.
4. **Kontak**: telepon & avatar (kolom `user`) yang boleh diubah sendiri.

Di luar scope: ubah NIDN/homebase/status (admin civitas), klaim tunjangan/kinerja resmi, riwayat jabatan fungsional (tidak ada skema).

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Profil (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Profil Dosen                                                                 │
├──────────────────────────────────────────────────────────────────────────────┤
│ Dr. Aris Munandar, S.Kom., M.Cs.                                             │
│ NIDN 0412088501 · S1 Teknik Informatika · Status: AKTIF                     │
│ Telepon: [____________]            [ Simpan Kontak ]                         │
├──────────────────────────────────────────────────────────────────────────────┤
│ Beban Periode Aktif: 12 SKS mengajar (rentang BKD 12–16 ✓) · 38 asuhan (≤45 ✓)│
│ Riwayat SKS: Ganjil 2025/2026: 12 · Genap 2024/2025: 14 · Ganjil 2024/2025: 9│
└──────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Satu kolom: kartu identitas, form kontak, kartu beban. Akses dari avatar/header akun.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Profil (`dosen` + `user`)
Sumber: `dosen.nidn` sebagai identitas login, `nama_lengkap`, `gelar_akademik`, `id_program_studi`, `status` (`AKTIF/TIDAK_AKTIF`). Field identitas read-only di UI dosen. Perlu presisi: `nama_lengkap` juga ada di tabel `user` — tampilkan dari `dosen` (profil akademik), perubahan nama resmi lewat admin civitas.

### 3.2 Beban (ambang existing, bukan aturan baru)
- Total SKS mengajar per periode dari `v_beban_dosen`/`kelas_dosen`+`mata_kuliah.sks`.
- Rentang sehat `AdminThresholds.bkdMin = 12`, `bkdMax = 16`; di bawah/atas → indikator informatif, bukan pemblokir apa pun.
- Asuhan: hitung `mahasiswa.id_dosen_wali = nidn`; peringatan via `overloadAsuhan()` (>45) di `advising.dart`.

### 3.3 Ubah kontak
Hanya `user.telepon`/`url_avatar` milik sendiri (route user yang ada, cek kepemilikan di service). Nama/email/NIDN tidak disentuh.

---

## 4. Logika Bisnis & Algoritma Penunjang

Tidak ada endpoint dosen baru untuk profil — pakai `GET /api/v1/auth/me` yang sudah ada (mengembalikan user+roles) dan jalur update user existing dengan cek `actor.id == target.id`. Beban dihitung service dashboard dosen (01) agar satu sumber.

---

## 5. Skema Data & Kueri Terkait

```sql
-- Ringkasan beban aktor (view v_beban_dosen 021 adalah agregat per dosen; bila
-- bentuknya tidak sesuai kebutuhan layar ini, query langsung di bawah):
SELECT pa.nama AS periode, COALESCE(SUM(mk.sks),0) AS total_sks
FROM kelas_dosen kd
JOIN kelas k ON k.id = kd.id_kelas
JOIN mata_kuliah mk ON mk.id = k.id_mata_kuliah
JOIN periode_akademik pa ON pa.id = k.id_periode_akademik
WHERE kd.id_dosen = :nidn_aktor
GROUP BY pa.nama, pa.tanggal_mulai ORDER BY pa.tanggal_mulai DESC;
```

---

## 6. Struktur Log Aktivitas

Ubah kontak mengikuti aksi update user existing; tampilan profil read-only. Jangan buat aksi audit baru untuk sekadar membuka halaman.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Status dosen `TIDAK_AKTIF` | Banner profil; login seharusnya sudah diblokir admin (deaktivasi akun) — halaman ini bukan jalur masuk kedua |
| Beban 0 SKS periode ini | Tampil "0 SKS", bukan menyembunyikan riwayat |
| Homebase kosong/null di data lama | Tampil "—", bukan crash (FK seharusnya NOT NULL di baseline; toleran untuk data impor) |
