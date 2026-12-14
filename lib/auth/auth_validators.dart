/// Validasi murni form login (tanpa Flutter agar mudah diuji).
///
/// Satu pintu login, tiga jenis identifier:
///   - email  → akun ADMIN, DOSEN, atau MAHASISWA
///   - NPM    → 10 digit, akun MAHASISWA
///   - NIDN   → minimal 8 digit, akun DOSEN
/// NIDN dan NPM sama-sama bisa 10 digit, jadi server yang menentukan jenis
/// akun lewat tabel asal (dosen/mahasiswa), bukan panjang string di klien.
final _emailRe = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');
final _digitsRe = RegExp(r'^[0-9]+$');

/// Validasi identifier login. Kembalikan pesan error atau null bila valid.
String? validateIdentifier(String? v) {
  final t = (v ?? '').trim();
  if (t.isEmpty) return 'Email, NPM, atau NIDN wajib diisi.';
  if (t.contains('@')) {
    return _emailRe.hasMatch(t) ? null : 'Format email tidak valid.';
  }
  if (!_digitsRe.hasMatch(t)) {
    return 'Gunakan email, NPM, atau NIDN (angka).';
  }
  if (t.length < 8) return 'NPM/NIDN minimal 8 digit.';
  return null;
}

/// NPM harus tepat 10 digit. Kembalikan pesan error atau null bila valid.
String? validateNpm(String? v) {
  final t = (v ?? '').trim();
  if (t.isEmpty) return 'NPM wajib diisi.';
  if (!_digitsRe.hasMatch(t)) return 'NPM hanya boleh angka.';
  if (t.length != 10) return 'NPM harus tepat 10 digit.';
  return null;
}

/// Login hanya butuh sandi non-kosong; kebijakan kompleks milik server.
String? validateLoginPassword(String v) {
  if (v.isEmpty) return 'Kata sandi wajib diisi.';
  return null;
}
