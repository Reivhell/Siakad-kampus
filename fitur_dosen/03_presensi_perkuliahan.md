# 03 — Presensi Perkuliahan

> Pencatatan kehadiran per pertemuan oleh dosen pengampu: buat pertemuan, absen massal peserta, rekap dan skrining ambang 75%. Pasangan tulis dari `fitur_admin/09` (monitoring).

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Buat pertemuan**: `pertemuan_ke` (otomatis berikutnya), tanggal, topik, metode (LURING/DARING/HYBRID), dosen pengajar (default pengampu, isi bila kuliah pengganti).
2. **Absen massal**: satu layar per pertemuan untuk semua peserta KRS AKTIF — HADIR / IZIN / SAKIT / ALPHA (+DISPENSASI dari admin).
3. **Ubah kehadiran** pertemuan yang belum dikunci periode.
4. **Rekap per kelas & skrining**: % kehadiran per mahasiswa, flag <75% memakai `evaluateUas` yang sama dengan admin.

Di luar scope: presensi mandiri mahasiswa/QR/check-in (tidak ada skema), dispensasi sepihak oleh dosen.

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Absensi Pertemuan (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────┐
│ TI101-A — Pertemuan ke-13 · [2026-01-12] · Topik: [Graf & Tree          ]    │
│ Metode: (•) Luring ( ) Daring ( ) Hybrid    Pengajar: [Anda ▾]                 │
├──────┬────────────────────────────┬──────────────────────────────────────────┤
│ NPM  │ Nama                       │ Kehadiran                                │
│ …034 │ Aditya Pratama             │ (•)Hadir ( )Izin ( )Sakit ( )Alpha         │
│ …050 │ Sari Wulandari             │ (•)Hadir ( )Izin ( )Sakit ( )Alpha         │
├──────┴────────────────────────────┴──────────────────────────────────────────┤
│ [Tandai Semua Hadir]                                  [ Batal ] [ Simpan ]   │
│ Rekap: Pertemuan 13/16 · <75%: 2 mahasiswa (lihat Rekap)                     │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Kartu per mahasiswa dengan segmented control kehadiran; tombol simpan lengket di bawah. Default belum terisi = belum dipilih (bukan ALPHA diam-diam).

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Pertemuan (`presensi`)
1. Unik per `(id_kelas, pertemuan_ke)` (baseline). `pertemuan_ke` = max+1 otomatis; dosen tidak mengisi manual.
2. Kolom metode & `id_dosen_pengajar` dari migration 010 (`presensi_id_dosen_pengajar_fkey` → `dosen.nidn`).
3. Target 16 pertemuan dari `AdminThresholds.meetingsTarget` — dashboard/admin menampilkan progres terhadap angka yang sama.

### 3.2 Pencatatan (`rekap_presensi`)
1. Satu baris per `(id_presensi, id_krs)`, status ∈ `HADIR, IZIN, SAKIT, ALPHA, DISPENSASI` (constraint 010).
2. Wajib lengkap: simpan ditolak bila ada peserta belum dipilih — cegah ALPHA tak sengaja.
3. `DISPENSASI` hanya boleh berasal dari `fn_admin_grant_attendance_dispensation` (020); UI dosen tidak menyediakan pilihan itu.
4. Ubah: update `rekap_presensi` pertemuan terkait selama periode aktif; perubahan dicatat audit `DOSEN_UBAH_PRESENSI`.

### 3.3 Skrining
Reuse `evaluateUas(total, hadir, dispensasi)` di `lib/admin/models/attendance.dart` dengan ambang `AdminThresholds.uasMinPct = 75.0`. Persentase = hadir(+dispensasi per rumus existing) / total pertemuan tercatat. Dosen melihat flag, **tidak memblokir UAS sendiri** — penegakan kartu UAS domain admin/mahasiswa.

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint: `POST /api/v1/dosen/presensi` (buat pertemuan) · `PUT /api/v1/dosen/presensi/:id/rekap` (absen batch). Service cek aktor ∈ `kelas_dosen` kelas tersebut; RLS `presensi_*`/`rekap_*` (022) adalah garis final.

```dart
// Reuse — jangan tulis ulang di modul dosen:
import '../../admin/models/attendance.dart'; // evaluateUas(), Eligibility
final e = evaluateUas(total: p.total, hadir: p.hadir, dispensasi: p.dispensasi);
final berisiko = e.pct < AdminThresholds.uasMinPct; // tampilkan di rekap 08
```

---

## 5. Skema Data & Kueri Terkait

```sql
CREATE TABLE public.presensi (           -- canonical baseline + 010
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    id_kelas uuid NOT NULL REFERENCES kelas(id) ON DELETE CASCADE,
    pertemuan_ke int NOT NULL CHECK (pertemuan_ke > 0),
    tanggal_pertemuan date NOT NULL,
    topik text,
    jam_mulai time, jam_selesai time,     -- 010
    metode text NOT NULL DEFAULT 'LURING'
        CHECK (metode IN ('LURING','DARING','HYBRID')),
    id_dosen_pengajar text REFERENCES dosen(nidn) ON DELETE SET NULL,
    UNIQUE (id_kelas, pertemuan_ke));
-- rekap_presensi: UNIQUE (id_presensi, id_krs); view siap pakai: v_rekap_presensi_mhs (021)
```

> Catatan: spec admin 09 masih menyebut tabel `detail_presensi` — skema live kanonis bernama `rekap_presensi`. Ikuti live.

---

## 6. Struktur Log Aktivitas

```json
{ "aksi": "DOSEN_CATAT_PRESENSI", "entitas": "presensi", "id_entitas": "<id_presensi>",
  "metadata": { "kelas": "TI101-A", "pertemuan_ke": 13, "hadir": 38, "alpha": 2 } }
```

Aksi valid ERD §3.19: `DOSEN_CATAT_PRESENSI`, `DOSEN_UBAH_PRESENSI`.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Pertemuan terduplikasi (klik simpan ganda) | Constraint unik menolak; UI reload daftar pertemuan |
| Mahasiswa baru masuk kelas di tengah semester | Baris rekap hanya untuk pertemuan setelah KRS AKTIF; total penyebut skrining per mahasiswa (rumus existing memperlakukan total tercatat) |
| Dosen pengganti mengisi | `id_dosen_pengajar` = NIDN pengganti; izin tulis tetap harus pengampu kelas terdaftar (RLS) — pengganti luar kelas_dosen tidak bisa akses, dicatat lewat pengampu |
| Salah absen kemarin | Ubah via pertemuan terkait (bukan buat pertemuan baru), audit `DOSEN_UBAH_PRESENSI` |
| Total pertemuan melebihi 16 | Tetap boleh catat; progres tampil apa adanya, penyebut skrining mengikuti yang tercatat |
