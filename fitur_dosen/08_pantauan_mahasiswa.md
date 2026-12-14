# 08 — Pantauan Mahasiswa (Early Warning)

> Sudut pandang dosen atas mahasiswa di kelas ampuan dan asuhannya: kehadiran <75%, IPS berisiko, distribusi nilai. Sisi baca dari monitoring admin 08/09/11 — bukan vonis administratif baru.

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Per kelas**: % hadir per mahasiswa, flag <75%; distribusi huruf setelah nilai terisi.
2. **Per asuhan**: IPS terakhir & tren, penanda SP (06), pertemuan bimbingan terakhir.
3. **Daftar perhatian**: gabungan flag kelas+asuhan terurut risiko — pintu masuk ke presensi (03), nilai (04), bimbingan (06).

Di luar scope: keputusan DO/cuti/yudisium (admin 12), surat peringatan resmi, mengubah nilai/presensi dari layar ini (kembali ke modul sumber).

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Daftar Perhatian (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────────┐
│ Pantauan — Periode Aktif                                                         │
├──────────┬───────────────┬──────────────────┬──────────────────┬──────────────────┤
│ NPM      │ Mahasiswa     │ Konteks          │ Sinyal           │ Aksi             │
│ …052     │ Dedi K.       │ Asuhan + TI101-A │ Hadir 68% · SP-2 │ [Bimbingan]      │
│ …061     │ Fitri R.      │ TI101-A          │ Hadir 73%        │ [Presensi Kelas] │
│ …077     │ Gilang A.     │ Asuhan           │ IPS 1.9          │ [Bimbingan]      │
├──────────┴───────────────┴──────────────────┴──────────────────┴──────────────────┤
│ TI101-A distribusi (baru 12 terisi): A1 AB2 B4 BC3 C1 D1 E0                       │
└──────────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Kartu perhatian per mahasiswa dengan chip sinyal; ketuk = lompat ke modul terkait.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Sinyal (semua reuse ambang existing — tidak ada ambang dosen baru)
| Sinyal | Rumus/sumber | Ambang |
|---|---|---|
| Kehadiran rendah | `evaluateUas` per (kelas, mahasiswa) | < `uasMinPct` 75% |
| IPS berisiko (asuhan) | IPS terakhir dari nilai final | < `atRiskIps` 2.0 |
| Level SP | `spLevel(...)` advising.dart | SP-1/2/3 (§06.3.3) |
| Nilai kelas anomali | distribusi huruf kelas | informatif saja |

### 3.2 Cakupan data
Hanya gabungan (a) peserta KRS AKTIF kelas ampuan aktor, dan (b) mahasiswa asuhan aktor. Mahasiswa tidak diampu dan bukan asuhan tidak muncul meski seprodi. Periode default aktif; riwayat boleh dibaca read-only.

### 3.3 Tindak lanjut
Layar ini tidak menulis apa pun. "Bimbingan" membuka 06 dengan mahasiswa terisi; "Presensi Kelas" membuka rekap 03. Tidak ada tombol intervensi langsung dari sini (mencegah perubahan tak ter-audit).

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint read: bagian dari `GET /api/v1/dosen/dashboard` (ringkas) / query pantauan di service yang sama. Perhitungan per mahasiswa men-delegasikan ke fungsi existing:

```dart
final e = evaluateUas(total: t, hadir: h, dispensasi: d);          // attendance.dart
final sp = spLevel(ipsHistory: [...], semester: s, totalSks: k, hasProposal: p); // advising.dart
```

---

## 5. Skema Data & Kueri Terkait

Pakai view existing (021): `v_rekap_presensi_mhs` (% kehadiran per mahasiswa), `v_khs` (nilai per mahasiswa per periode untuk IPS), `v_krs_detail` (konteks kelas). Tanpa view/table baru; filter tambahan keanggotaan (`kelas_dosen`/`id_dosen_wali`) tetap di service + RLS.

---

## 6. Struktur Log Aktivitas

Read-only — tidak menulis log.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Belum ada pertemuan tercatat | Sinyal kehadiran tidak ditampilkan (hindari 0% palsu) |
| Nilai belum final di kelas | IPS tidak dihitung dari draft; distribusi bertanda "sementara" |
| Mahasiswa sudah mengundurkan diri (KRS BATAL) | Keluar dari pantauan kelas; tetap di asuhan bila masih asuhan |
| Duplikasi konteks (asuhan sekaligus peserta) | Satu baris, konteks digabung ("Asuhan + TI101-A") |
