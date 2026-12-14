# 06 — Bimbingan Akademik

> Catatan konsultasi PA dengan mahasiswa asuhan dan penanda peringatan studi (SP). Sisi PA dari `fitur_admin/11` (plotting & monitoring wali).

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Daftar asuhan**: mahasiswa dengan `id_dosen_wali = aktor`, ringkas semester, total SKS, IPK terakhir.
2. **Catat bimbingan**: tanggal, topik, catatan dosen, solusi/rekomendasi per konsultasi.
3. **Penanda SP**: level SP-1/2/3 dari `spLevel()` existing sebagai bahan pembinaan.
4. **Riwayat per mahasiswa**: kronologi bimbingan satu mahasiswa.

Di luar scope: plotting/mutasi PA, menerbitkan surat peringatan resmi (domain admin 11/15), chat/pesan dengan mahasiswa.

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Asuhan & Riwayat (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────────┐
│ Wali — Bimbingan Akademik                                                        │
├──────────┬────────────────┬────────┬───────┬────────┬─────────────────────────────┤
│ NPM      │ Mahasiswa      │ Smt    │ IPK   │ ∑SKS   │ Tanda                      │
│ …034     │ Aditya Pratama │ 5      │ 3.20  │ 96     │ —                          │
│ …052     │ Dedi K.        │ 6      │ 1.85  │ 72     │ SP-2 (IPS <2 dua smt)      │
├──────────┴────────────────┴────────┴───────┴────────┴─────────────────────────────┤
│ Dedi K. — Riwayat:                                                               │
│ 2026-01-10 · KRS & beban · "Kurangi jadi 18 SKS, fokus perbaikan nilai C"         │
│ 2025-11-02 · Motivasi    · "Proposal belum…"  [ + Catat Bimbingan ]              │
└──────────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Daftar asuhan sebagai kartu; ketuk → riwayat + form catat di sheet bawah.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Catatan bimbingan (`bimbingan_akademik`, migration 010)
Kolom kanonis: `id_mahasiswa (npm)`, `id_dosen (nidn)`, `id_periode_akademik`, `tanggal_konsultasi`, `topik_bimbingan` (wajib), `catatan_dosen` (wajib), `solusi_rekomendasi`, `status_verifikasi_krs`.

### 3.2 Aturan tulis
1. Hanya untuk asuhan sendiri (`id_dosen_wali = aktor`); `id_dosen` diisi aktor, tidak bisa diisi dosen lain (RLS `bimbingan_dosen_write`, 022).
2. Periode = periode aktif saat dicatat; tanggal default hari ini, boleh mundur terbatas ke tanggal konsultasi nyata (tidak boleh masa depan).
3. Catatan bersifat append (riwayat tidak diedit diam-diam); koreksi = entri baru yang merujuk.

### 3.3 Penanda SP (tampil, bukan vonis)
Reuse `spLevel(ipsHistory, semester, totalSks, hasProposal)` di `lib/admin/models/advising.dart` dengan ambang `AdminThresholds` (`ipkLulusMin` 2.0, `spTengahSemester` 6, `spTengahSks` 80, `masaStudiWarn` 12):
- **SP-1**: IPS terakhir <2.0 · **SP-2**: dua semester beruntun <2.0 atau smt 6 & SKS <80 · **SP-3**: smt ≥12 tanpa proposal.
UI menampilkan alasan levelnya; penerbitan surat/keputusan = admin.

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint: `GET /api/v1/dosen/wali/bimbingan?npm=` · `POST /api/v1/dosen/wali/bimbingan`. Beban asuhan dinilai dengan `overloadAsuhan(total)` (ambang `asuhanOverload` 45) dari advising.dart yang sama.

---

## 5. Skema Data & Kueri Terkait

```sql
CREATE TABLE public.bimbingan_akademik (    -- 010
    id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    id_mahasiswa text NOT NULL REFERENCES mahasiswa(npm) ON DELETE CASCADE,
    id_dosen text NOT NULL REFERENCES dosen(nidn) ON DELETE RESTRICT,
    id_periode_akademik uuid NOT NULL REFERENCES periode_akademik(id),
    tanggal_konsultasi date NOT NULL DEFAULT CURRENT_DATE,
    topik_bimbingan text NOT NULL,
    catatan_dosen text NOT NULL,
    solusi_rekomendasi text,
    status_verifikasi_krs boolean NOT NULL DEFAULT false,
    dibuat_pada timestamptz NOT NULL DEFAULT now());
CREATE INDEX idx_bimbingan_dosen ON bimbingan_akademik (id_dosen);
```

---

## 6. Struktur Log Aktivitas

Usulan aksi (tambahkan saat F5): `DOSEN_BUAT_BIMBINGAN` — metadata: npm, topik singkat, id bimbingan. Isi catatan sensitif **tidak** disalin ke metadata log (cukup di tabel bimbingan, dibatasi RLS).

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Asuhan banyak (>45) | Peringatan beban tampil; antrean approval tetap jalan (tidak diblokir) |
| Mahasiswa asuhan belum punya riwayat IPS | Penanda SP kosong, jangan menampilkan SP-1 palsu |
| PA berganti (admin memutasi) | Riwayat lama tetap terbaca sebagai histori penulisan oleh PA lama; entri baru oleh PA baru |
| Catatan berisi data sensitif | Akses tabel dibatasi RLS PA pemilik; tidak masuk audit metadata (§6) |
