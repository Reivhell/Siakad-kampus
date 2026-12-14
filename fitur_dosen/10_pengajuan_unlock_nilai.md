# 10 — Pengajuan Unlock Nilai (P2, Terblokir)

> Jalur dosen meminta pembukaan kunci nilai yang sudah final untuk perbaikan, dengan eksekusi tetap di admin. **Status: P2 dan terblokir** — lihat §3.2. Pasangan pengajuan dari `fitur_admin/08 §3.4` (kebijakan unlock admin).

---

## 1. Tujuan & Ruang Lingkup Fitur

### Ruang Lingkup Modul:
1. **Ajukan perbaikan nilai** untuk kelas final yang diampu (utama): kelas, mahasiswa terdampak, alasan, nomor berita acara perbaikan.
2. **Lihat status pengajuan**: dikirim / disetujui-admin (nilai terbuka) / ditolak.
3. Setelah admin membuka kunci, dosen memperbaiki & memfinalisasi ulang di modul 04.

Di luar scope: membuka kunci sendiri, memilih durasi unlock, pemberitahuan otomatis ke mahasiswa.

---

## 2. Desain Antarmuka Pengguna & Wireframe ASCII

### 2.1 Form Pengajuan (Desktop / Web ≥ 1024 px)
```
┌──────────────────────────────────────────────────────────────────────────────┐
│ Ajukan Perbaikan Nilai — TI101-A (FINAL 28 Jan 2026)                         │
│ Nomor Berita Acara*: [ BA-REV-NILAI/FTI/2026/012                       ]     │
│ Alasan*: (o) Koreksi nilai UAS   ( ) Nilai tugas susulan berizin             │
│ Mahasiswa terdampak*: [ pilih dari peserta kelas ▾ ] (bisa banyak)           │
│ Catatan: [____________________________________________________________]      │
│ Nilai terkunci. Pengajuan diproses admin — perbaikan hanya setelah disetujui.│
│                                            [ Batal ] [ Kirim Pengajuan ]     │
└──────────────────────────────────────────────────────────────────────────────┘
```

### 2.2 Mobile (< 600 px)
Form yang sama dalam sheet; daftar mahasiswa terdampak = multi-pilih kartu peserta.

---

## 3. Rincian Fitur & Aturan Bisnis

### 3.1 Alur
```
Nilai FINAL → dosen ajukan (modul ini) → admin setujui (fn_admin_unlock_class_grades)
            → dosen perbaiki + finalisasi ulang (04) → terkunci kembali
            → admin tolak → tetap FINAL, dosen melihat alasan
```

### 3.2 Blocker (kenapa P2)
Fungsi live admin `fn_admin_unlock_class_grades` (020) hanya mengembalikan `sudah_final=false` per kelas. Kolom `kunci_terbuka_hingga` dan auto-relock yang disebut spec admin 08 **tidak ada di migration mana pun** (terverifikasi grep). Tanpa itu:
- tidak ada batas waktu perbaikan yang ditegakkan DB,
- status "pengajuan" tidak punya tabel/kolom tempat tinggal.

Syarat buka modul ini: (1) migration kolom pengajuan/unlock + relock terjadwal, (2) keputusan institusi soal berita acara. Sampai itu ada, koreksi nilai final = proses manual admin — jangan buat UI pengajuan fiktif.

### 3.3 Bila dibuka kelak
1. Hanya pengampu utama yang mengajukan; satu pengajuan aktif per kelas.
2. Admin adalah satu-satunya eksekutor unlock; dosen tidak punya endpoint tulis ke `sudah_final` selain finalisasi (04).
3. Perbaikan mengikuti penetapan admin (kelas penuh atau mahasiswa terpilih — sesuai kolom kelak).

---

## 4. Logika Bisnis & Algoritma Penunjang

Belum ada endpoint. Bentuk kelak: `POST /api/v1/dosen/nilai/unlock-request` (buat pengajuan) · `GET /api/v1/dosen/nilai/unlock-request?kelas=` (status). Service cek pengampu utama sebelum menerima.

---

## 5. Skema Data & Kueri Terkait

Belum ada tabel pengajuan. Opsi migration kelak (keputusan, bukan asumsi): tabel `pengajuan_unlock_nilai` (id_kelas, diajukan_oleh nidn, nomor_ba, alasan, mahasiswa_terdampak[], status, *_pada) **atau** kolom pada `nilai`. Tambahkan metode `kunci_terbuka_hingga` + job relock `UPDATE nilai SET sudah_final=true WHERE kunci_terbuka_hingga < now() AND sudah_final=false` bila auto-relock disetujui.

---

## 6. Struktur Log Aktivitas

Usulan saat modul dibuka: `DOSEN_AJUKAN_UNLOCK_NILAI` (metadata: kelas, nomor BA, mahasiswa terdampak). Persetujuan admin sudah tercatat sebagai aksi admin terkait di spec 08.

---

## 7. Penanganan Kasus Khusus (Edge Cases)

| Skenario | Penanganan |
|---|---|
| Kelas belum final | Tidak perlu unlock — edit langsung di 04 |
| Pengajuan ganda kelas sama | Tolak yang kedua selama pengajuan pertama belum diputus |
| Admin membuka, dosen tidak kunjung memperbaiki | (Kelak) auto-relock DB; tanpa itu admin mengunci manual — risiko tertulis di Dosen.md §7.3 |
| Berita acara tidak ada | Form menolak kirim; nomor BA wajib |
