# Audit Backend SIAKAD

Tanggal: 2026-12-10

## Ringkasan

Backend (`web_server` + `sia_backend_core` / `_postgres` / `_supabase`) sudah
memakai database nyata, bukan mock. Temuan yang bisa diperbaiki tanpa mengubah
kontrak frontend sudah diperbaiki. Modul frontend yang masih berupa simulasi
berbasis seed **tidak dihapus** dan dicatat di bagian akhir.

## Kebijakan login (berlaku sekarang)

| Identifier | Akun yang boleh | Sumber pencocokan |
|---|---|---|
| email | role `ADMIN`, `DOSEN`, atau `MAHASISWA` | `public.user.email` |
| NPM | hanya role `MAHASISWA` | `public.mahasiswa.npm` |
| NIDN | hanya role `DOSEN` | `public.dosen.nidn` |

- Role diperiksa setelah password benar, lewat `HAVING` di SQL
  (`PostgresBackend.authenticate`) atau `_resolveLoginEmail` +
  `_emailIfRole` (`SupabaseBackend.authenticate`).
- NPM dan NIDN sama-sama angka 10 digit. Jenis akun tidak ditebak dari panjang
  string, tetapi dari tabel asal (`mahasiswa` / `dosen`).
- Email boleh dipakai semua akun yang punya role dikenal, asalkan password
  benar. Ini mempermudah akun seed (`admin@`, `dosen@`, `mahasiswa@`) dan
  tetap menolak email tanpa role dikenal.
- Input non-email/non-angka ditolak di `AuthService.login` sebelum menyentuh
  database.
- Endpoint menerima alias field `identifier`, `email`, `npm`, `nidn`, atau
  `username` agar klien lama tetap kompatibel.

Verifikasi lokal (`psql`, logika identik dengan backend):

```
admin@kampus.ac.id     + Admin#12345 → login (ADMIN)
mahasiswa@kampus.ac.id + Mhs#12345   → login (MAHASISWA)
dosen@kampus.ac.id     + Dosen#12345 → login (DOSEN)
2510100001             + Mhs#12345   → login (MAHASISWA)
0101010101             + Dosen#12345 → login (DOSEN)
2510100001             + Admin#12345 → DENIED
```

## Temuan yang diperbaiki

1. **Autentikasi terlalu longgar** — sebelumnya email siapa pun bisa login dan
   NPM/NIDN tidak dibatasi role. Sekarang sesuai tabel di atas.
2. **Sesi service-role Supabase tercemar** — `signInWithPassword` mengubah sesi
   client. Autentikasi Supabase sekarang memakai client sementara
   (`autoRefreshToken: false`) yang langsung di-dispose.
3. **Update telepon di Supabase rusak** — memakai subquery di `inFilter` yang
   tidak valid untuk PostgREST. Sekarang lookup `id_user` lalu update biasa.
4. **Password default hardcoded** — `SIAKAD#2026` / `NPM#DDMMYY` dihapus.
   Pembuatan user/civitas wajib menyertakan password minimal 8 karakter
   (validasi di service + backend).
5. **Reset password hanya UI** — sebelumnya tombol reset tidak memanggil API.
   Sekarang `PATCH /api/v1/users/{id}` dengan `password` memanggil
   `UserService.resetPassword` (admin-only, min 8) yang menulis ke
   `auth.users.encrypted_password` (Postgres) atau
   `auth.admin.updateUserById` (Supabase), plus audit.
6. **Verifikasi surat palsu** — route `GET /api/v1/letters/verify/{token}`
   sebelumnya mengembalikan data contoh. Sekarang memanggil `fn_verify_letter`
   dengan validasi UUID dan 404 bila tidak ada.
7. **Middleware tidak lengkap** — `SUPABASE_URL` /
   `SUPABASE_SERVICE_ROLE_KEY` tidak diteruskan, `APP_ENV` salah baca
   (`Platform.environment` alih-alih dotenv), CORS/OPTIONS tidak ada. Sudah
   diperbaiki.
8. **Tanggal periode tidak valid → 500** — `master/periode` sekarang
   mengembalikan 400 dengan pesan jelas.
9. **Guard admin** — admin tidak bisa menonaktifkan akun sendiri atau mencabut
   role `ADMIN` miliknya sendiri.

## Perubahan perilaku yang perlu diketahui

- Membuat pengguna atau mahasiswa/dosen **wajib** mengirim `password`
  (minimal 8 karakter). Frontend admin sudah menambahkan field password.
- Login frontend menerima email/NPM/NIDN, bukan hanya NPM.
- `.env` kembali menunjuk database lokal. Untuk Supabase, ganti
  `DATABASE_URL` dengan nilai `SUPABASE_DB_URL` (jangan dicetak ke log).

## Belum ditangani (butuh keputusan)

Supabase project `kdmpvaweohtdbhokmvhw` tidak dapat dijangkau saat audit
(DNS `NXDOMAIN`, REST `000`, pooler `tenant/user not found`). Verifikasi
end-to-end terhadap Supabase belum bisa dijalankan; verifikasi login dilakukan
terhadap database lokal yang datanya identik.

Halaman admin berikut masih **simulasi berbasis seed**: tidak memanggil API,
mengubah `setState`, dan mengklaim aktivitas yang tidak tercatat.

- `lib/admin/pages/krs_page.dart`
- `lib/admin/pages/scheduling_page.dart`
- `lib/admin/pages/grades_page.dart`
- `lib/admin/pages/attendance_page.dart`
- `lib/admin/pages/curriculum_page.dart`
- `lib/admin/pages/advisor_page.dart`
- `lib/admin/pages/letters_page.dart`
- `lib/admin/pages/graduation_page.dart`
- `lib/admin/pages/transfer_page.dart`
- `lib/admin/pages/feeder_page.dart`

Model seed terkait: `attendance_seed`, `audit_seed`, `civitas_seed`,
`curriculum_seed`, `dashboard_seed`, `fase5_seed`, `fase5b_seed`,
`grades_seed`, `krs_seed`, `master_seed`, `scheduling_seed`, `users_seed`.

Halaman yang sudah memakai API: `admin_dashboard_page`, `master_page`,
`users_page`, `civitas_page`, `audit_page`.

## Pengujian

- `dart analyze` bersih: `sia_backend_core`, `sia_backend_postgres`,
  `sia_backend_supabase`, `web_server`.
- `dart test` lulus: `sia_backend_core` (identifier + services + token).
- `flutter test test/auth_validators_test.dart` lulus.
- `flutter analyze` masih melaporkan error di `lib/mahasiswa/**` dan
  `lib/shared/login/role_gate.dart`; itu pekerjaan paralel yang belum
  diselesaikan, bukan dari perubahan audit ini.
