# 09 — Cetak Rekap Kelas (P2)

> Unduh/cetak daftar nilai dan rekap presensi satu kelas ampuan per periode. P2 — dibangun hanya bila kebutuhan nyata muncul; ekspor kampus resmi tetap domain admin (KHS/transkrip di `fitur_admin/08`).

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Rekap nilai kelas**: peserta, komponen, NA, huruf; status draft/final jelas di dokumen.
2. **Rekap presensi kelas**: pertemuan, status per mahasiswa, % hadir.
3. Format: PDF (paket `pdf` sudah di `pubspec.yaml`) lewat dialog cetak browser/unduh.

Di luar scope: KHS/transkrip resmi (admin), tanda tangan digital/QR verifikasi, ekspor massal semua kelas, Excel (kecuali diminta — CSV dari data yang sama murah dibuat di service bila perlu).

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Dialog Cetak (Desktop / Mobile sama)
```
┌──────────────────────────────────────────────────────────────────┐
│ Cetak Rekap — TI101-A (Ganjil 2025/2026)                         │
│ (•) Nilai kelas     ( ) Presensi kelas                           │
│ [✓] Sertakan komponen (Tugas/UTS/UAS)   Periode: aktif           │
│ Catatan: dokumen kerja dosen — bukan dokumen resmi kampus.       │
│                                [Batal] [ Unduh PDF ]             │
└──────────────────────────────────────────────────────────────────┘
Dokumen hasil (ringkas):
┌──────────────────────────────────────────────────────────────────┐
│ REKAP NILAI KELAS TI101-A — Algoritma & Pemrograman I (3 SKS)    │
│ Dosen: Dr. Aris Munandar · Dibuat: <tanggal> · Status: DRAFT/FINAL│
│ NPM │ Nama │ Tugas │ UTS │ UAS │ NA │ Huruf                      │
│ …034│ …    │  80   │ 75  │ 82  │79.5│  B                         │
└──────────────────────────────────────────────────────────────────┘
```

---

## 3. Rincian Fitur & Aturan Bisnis

1. Hanya kelas ampuan aktor; service cek keanggotaan yang sama seperti 02/04.
2. Label status wajib: draft (belum final semua) vs final — dokumen draft tidak boleh terlihat resmi. Header dokumen mencantumkan "Dokumen kerja dosen".
3. Isi dokumen = data yang sama dengan grid 03/04 pada saat unduh (tidak ada perhitungan PDF terpisah; NA/huruf dari `nilai` tersimpan).
4. Unduh tidak mengubah data → tanpa audit log (kecuali kebijakan institusi kelak mensyaratkan).

---

## 4. Logika Bisnis & Algoritma Penunjang

UI membangun PDF dari DTO yang sudah dimuat layar 03/04 (atau endpoint read yang sama) memakai package `pdf` di `lib/dosen/` — tidak ada endpoint cetak baru. Urut peserta: nama alfabetis (sama dengan 02).

---

## 5. Skema Data & Kueri Terkait

Tidak ada tabel/kolom baru. Query instance dari 02 (peserta), 03 (`v_rekap_presensi_mhs`), 04 (`nilai` via `krs`).

---

## 6. Struktur Log Aktivitas

Tidak mencatat unduhan (read-only). Bila kelak wajib audit ekspor, tambahkan aksi `DOSEN_CETAK_REKAP` berisi id kelas + jenis rekap — jangan simpan isi dokumen di log.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Kelas belum ada nilai/presensi | PDF tetap dibuat bertanda kosong, atau tombol nonaktif dengan alasan — pilih satu, konsisten |
| Kelas besar (>100 peserta) | PDF multi-halaman; uji render bukan satu baris raksasa |
| Perangkat tanpa lihat PDF | Unduh file; browser desktop cetak via dialog OS |
