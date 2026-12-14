# 05 — Dosen Wali: Persetujuan KRS

> Antrean persetujuan KRS mahasiswa asuhan oleh Dosen Wali (PA): setujui atau tolak dengan catatan. Sisi PA dari `fitur_admin/07` (administrasi KRS) dan `fitur_admin/11 §3.2` (bypass).

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Antrean approval**: KRS asuhan berstatus `MENUNGGU_APPROVAL` pada periode aktif.
2. **Review sebelum putus**: total SKS rencana, bentrok jadwal antar-kelas, plafon SKS berdasar IPS lampau.
3. **Setujui** → KRS `AKTIF`, flag PA terisi. **Tolak** → `BATAL` + catatan wajib untuk mahasiswa.
4. **Riwayat putusan** periode berjalan (read-only).

Di luar scope: plotting PA (admin 11), force-add/override (admin 07), emergency bypass atas nama PA (`fn_admin_emergency_bypass_krs` — admin yang mengeksekusi setelah syarat `bypassEligible` terpenuhi).

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Antrean Approval (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────────┐
│ Wali — Persetujuan KRS                          Periode: [Ganjil 2025/2026 ▾]     │
├──────────┬───────────────┬──────┬──────────┬──────────────────┬──────────────────┤
│ NPM      │ Mahasiswa     │ SKS  │ IPS Lalu │ Bentrok          │ Aksi             │
│ …034     │ Aditya P.     │ 21   │ 3.2      │ Tidak ada        │ [Setujui][Tolak] │
│ …051     │ Rina          │ 24   │ 1.8      │ TI101-A × TI202-B│ [Setujui][Tolak] │
├──────────┴───────────────┴──────┴──────────┴──────────────────┴──────────────────┤
│ Detail …034: TI101-A (3) · TI102-A (3) · … Total 21/24 SKS (plafon IPS 3.2)      │
│ Catatan tolak: [______________________________________________]  (wajib)        │
└──────────────────────────────────────────────────────────────────────────────────┘
```
Setujui pada baris dengan bentrok/plafon dilampaui → tombol nonaktif dengan alasan tampil; PA tetap bisa menolak + catatan.

### 2.2 Mobile (< 600 px)
Kartu antrean: nama, total SKS, badge bentrok/plafon, tombol Setujui/Tolak (tolak membuka sheet catatan).

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Siapa berhak memutuskan
Hanya PA mahasiswa tersebut: `mahasiswa.id_dosen_wali = NIDN aktor`. Bukan pengampu kelasnya, bukan dosen lain di prodi yang sama. (RLS live saat ini salah alamat — lihat §7.1 Dosen.md dan §5 di bawah; perbaikan adalah prasyarat modul ini.)

### 3.2 Alur status (`krs.status`, constraint 010)
```
MENUNGGU_APPROVAL ── setujui ──▶ AKTIF    (disetujui_oleh_pa=true, disetujui_oleh=uid PA, disetujui_pada=now)
                  └─ tolak ────▶ BATAL   (catatan_pa wajib)
DRAFT tetap milik mahasiswa (belum masuk antrean PA)
```

### 3.3 Validasi sebelum setuju (tampil + gate)
1. **Plafon SKS** dari IPS lampau: tabel `AdminThresholds` (plafonCumlaude 24 … plafonMin 12, `ipsCumlaude` dst.) dan logika KRS admin existing (`lib/admin/models/krs.dart`) — reuse.
2. **Bentrok jadwal**: irisan `jadwal_kelas` antar-kelas dalam rencana (mesin existing di `lib/admin/models/scheduling.dart` / rules admin).
3. Pelanggaran 1–2 → setujui diblokir di UI **dan** service; mahasiswa memperbaiki rencana (modul mahasiswa) lalu status kembali `MENUNGGU_APPROVAL`.

### 3.4 Setelah putusan
Mahasiswa melihat status + `catatan_pa` di halaman KRS-nya (pola `MahasiswaKrsPage` sudah menampilkan "Menunggu PA"). Putusan tercatat audit (§6). Tidak ada edit putusan — koreksi = mahasiswa ajukan ulang / admin intervensi.

---

## 4. Logika Bisnis & Algoritma Penunjang

Endpoint: `GET /api/v1/dosen/wali/krs` (antrean + validasi) · `POST /api/v1/dosen/wali/krs` (setujui/tolak). Service: cek PA → cek validasi → tulis status+flag dalam satu transaksi.

```dart
// Reuse aturan admin, jangan buat versi dosen:
final plafon = plafonSksUntukIps(ipsLalu);                 // lib/admin/models/krs.dart
final bentrok = cekBentrok(rencanaKelasIds);               // rules scheduling admin
if (bentrok.isNotEmpty || totalSks > plafon) throw ValidationException('…');
```

---

## 5. Skema Data & Kueri Terkait

Kolom PA sudah ada (010): `krs.disetujui_oleh_pa boolean`, `catatan_pa text`, `disetujui_pada timestamptz`, `disetujui_oleh uuid → "user"(id)`; status ∈ `DRAFT, MENUNGGU_APPROVAL, AKTIF, BATAL, MENGUNDURKAN_DIRI`.

```sql
-- Policy RLS yang BENAR untuk approval (perbaikan atas 022 krs_update_pa):
-- USING (status='MENUNGGU_APPROVAL' AND EXISTS (
--   SELECT 1 FROM mahasiswa m
--   WHERE m.npm = krs.id_mahasiswa AND m.id_dosen_wali = fn_current_dosen_nidn()))
-- WITH CHECK (status IN ('AKTIF','BATAL'))
```

---

## 6. Struktur Log Aktivitas

Usulan aksi baru (belum di ERD §3.19 — tambahkan saat F5):
```json
{ "aksi": "DOSEN_SETUJUI_KRS", "entitas": "krs", "id_entitas": "<id_krs>",
  "metadata": { "npm": "2410010034", "total_sks": 21, "periode": "Ganjil 2025/2026" } }
```
`DOSEN_TOLAK_KRS` dengan `metadata.catatan` berisi alasan penolakan.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Dosen bukan PA siapa pun | Antrean kosong + empty state "Tidak memiliki mahasiswa asuhan" |
| Mahasiswa pindah PA di tengah periode (admin) | Antrean mengikuti `id_dosen_wali` terkini |
| PA tidak login sampai portal KRS ditutup | Domain admin: `bypassEligible` (≤24 jam, ≥2 reminder, SKS ok, tanpa bentrok) di `advising.dart` → admin yang bypass; PA tidak bisa bypass atas nama sendiri |
| Setujui ganda (dua klik/perangkat) | Transaksi + cek status = `MENUNGGU_APPROVAL`; klik kedua ditolak |
| Mahasiswa edit KRS yang sudah disetujui | Di luar wewenang PA; alur mahasiswa membatasi ke DRAFT/MENUNGGU (`krs_update_self` 022) |
