# 04 — Nilai & Finalisasi

> Input komponen nilai per peserta kelas ampuan dan finalisasi kelas oleh pengampu utama. Pasangan tulis dari `fitur_admin/08` (monitoring + unlock admin).

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Grid nilai per kelas**: nilai Tugas, UTS, UAS per peserta KRS AKTIF; sel kosong = belum dinilai.
2. **Hitung otomatis**: nilai akhir (NA) tertimbang + huruf + bobot — dihitung server, bukan dipercaya dari klien.
3. **Draft vs final**: bebas edit saat draft; finalisasi mengunci kelas (`sudah_final`, `disubmit_pada`).
4. **Statistik kelas**: distribusi huruf & rata-rata (bahan pantauan 08).
5. **Pengajuan perbaikan pasca-final**: hanya pengajuan (10); eksekusi unlock tetap admin.

Di luar scope: mengubah nilai kelas lain, unlock sendiri, mengubah bobot komponen global (kebijakan kurikulum/admin), input nilai untuk KRS non-AKTIF.

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Grid Nilai (Desktop / Web ≥ 1024 px)
```
┌────────────────────────────────────────────────────────────────────────────────────┐
│ TI101-A — Nilai                     Bobot: Tugas 20% · UTS 30% · UAS 50%           │
│ Status: DRAFT (12/40 terisi)                                  [ Finalisasi Kelas ] │
├──────────┬──────────────────┬────────┬────────┬────────┬───────┬──────┬─────────────┤
│ NPM      │ Nama             │ Tugas  │ UTS    │ UAS    │ NA    │ Huruf│ Validasi    │
│ …034     │ Aditya Pratama   │  80    │  75    │  82    │ 79.50 │ B    │             │
│ …050     │ Sari Wulandari   │        │  90    │        │  —    │  —   │ UAS kosong  │
├──────────┴──────────────────┴────────┴────────┴────────┴───────┴──────┴─────────────┤
│ Distribusi (terisi): A 3 · AB 5 · B 8 · BC 2 · C 1 · D 0 · E 0                     │
└────────────────────────────────────────────────────────────────────────────────────┘
```
Kelas FINAL: seluruh grid read-only + badge "Final · 28 Jan 2026 14:22" + tombol nonaktif; CTA koreksi → modul 10.

### 2.2 Mobile (< 600 px)
Satu kartu per mahasiswa (3 field + NA/huruf live). Finalisasi via dialog konfirmasi berisi jumlah peserta & distribusi.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Komponen & rumus (reuse, jangan duplikasi)
1. Komponen skema live: `nilai_tugas`, `nilai_uts`, `nilai_uas` — masing-masing 0–100 (CHECK baseline). Presensi **bukan** komponen nilai di skema `nilai`; jangan tampilkan sebagai komponen tanpa migration.
2. NA = `weightedFinal(weights, scores)` (`lib/admin/models/grading.dart`) — menolak bila total bobot ≠100%. Default bila kelas belum punya bobot khusus: Tugas 20 / UTS 30 / UAS 50.
3. Huruf/bobot dari `convertScore` + satu-satunya tabel `gradeBobot` (`lib/admin/rules/grade_scale.dart`: A 4.0 … E 0.0; lulus minimal C via `isPassingGrade`).
4. Klien mengirim komponen saja; server menghitung `nilai_akhir`, `huruf_nilai`, `bobot_nilai` (010). Huruf dari payload klien diabaikan/ditolak.

### 3.2 Hak tulis & finalisasi
1. Input komponen: pengampu utama **dan** co-dosen kelas itu (RLS `nilai_insert/update_dosen`, 022).
2. Finalisasi: **pengampu utama saja** (keputusan Dosen.md §1 — service cek `pengampu_utama`; policy RLS saat ini menyamakan semua pengampu, celah §7.2 Dosen.md).
3. Pra-syarat final: semua peserta KRS AKTIF punya ketiga komponen (atau baris nilai ditandai lengkap eksplisit). UI menampilkan yang kosong; server menolak finalisasi tidak lengkap.
4. Setelah final: trigger `kunci_nilai()` (020) menolak UPDATE komponen/huruf — UI read-only adalah cermin, bukan penjaga.

### 3.3 Mahasiswa mengulang (retake)
Satu baris `nilai` per `id_krs`; retake = KRS baru di kelas baru. Perhitungan IPK best-grade tetap domain admin (`calcIpk` existing) — modul ini tidak menghitung IPK.

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint: `PUT /api/v1/dosen/nilai` (upsert komponen batch per kelas) · `POST /api/v1/dosen/nilai/finalisasi`.

```dart
// Server (DosenService) — logika sama dengan klien, sumber kebenaran di server:
final na = weightedFinal({'tugas': 20, 'uts': 30, 'uas': 50}, scores); // grading.dart
final r  = convertScore(na);                                            // A/AB/.../E + bobot
// simpan nilai_akhir=na, huruf_nilai=r.huruf, bobot_nilai=r.bobot
```

---

## 5. Skema Data & Kueri Terkait

```sql
CREATE TABLE public.nilai (                -- canonical baseline + 010
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    id_krs uuid NOT NULL UNIQUE REFERENCES krs(id) ON DELETE CASCADE,
    nilai_uts numeric(5,2) CHECK (nilai_uts BETWEEN 0 AND 100),
    nilai_uas numeric(5,2) CHECK (nilai_uas BETWEEN 0 AND 100),
    nilai_tugas numeric(5,2) CHECK (nilai_tugas BETWEEN 0 AND 100),
    nilai_akhir numeric(5,2) CHECK (nilai_akhir BETWEEN 0 AND 100),
    huruf_nilai text CHECK (huruf_nilai IN ('A','AB','B','BC','C','D','E')),
    bobot_nilai numeric(3,2),              -- 010, diturunkan dari huruf
    sudah_final boolean NOT NULL DEFAULT false,
    disubmit_pada timestamptz,
    diperbarui_pada timestamptz NOT NULL DEFAULT now());
```

> Jalur ke kelas selalu `nilai → krs.id_kelas`. Contoh SQL di `fitur_admin/08` memakai `nilai.id_kelas/id_mahasiswa` — itu sketsa spec, **bukan skema live**; jangan ikuti.

---

## 6. Struktur Log Aktivitas

```json
{ "aksi": "DOSEN_FINALISASI_NILAI", "entitas": "nilai", "id_entitas": "<id_kelas>",
  "metadata": { "kelas": "TI101-A", "peserta": 40, "distribusi": {"A":3,"AB":5,"B":8} } }
```

Aksi valid: `DOSEN_INPUT_NILAI`, `DOSEN_FINALISASI_NILAI` (ERD §3.19). Nilai sebelum/sesudah finalisasi masuk `metadata` bila perlu audit perubahan komponen (`DOSEN_INPUT_NILAI`).

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Nilai di luar 0–100 | Ditolak UI (input) + CHECK DB; server melempar validasi 400 |
| Finalisasi saat komponen belum lengkap | Server menolak; UI menandai baris kosong |
| Co-dosen mencoba finalisasi | 403 dari service (utama saja) |
| Edit setelah final | Ditolak trigger `kunci_nilai()`; jalur sah = pengajuan unlock (10) → admin |
| Peserta drop di tengah (KRS → BATAL) | Baris nilai dari KRS non-AKTIF dikeluarkan dari grid & syarat final kelas |
| Deadline monitoring admin | Dashboard 01 menampilkan sisa hari; keterlambatan tetap bisa final sampai admin mengunci periode |
