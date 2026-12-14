/// Aturan identifier login:
///   - email  → hanya akun ber-role ADMIN
///   - angka  → NPM (mahasiswa) atau NIDN (dosen), dicocokkan ke tabel asal
///
/// NIDN dan NPM sama-sama bisa 10 digit, jadi jenis akun tidak boleh ditebak
/// dari panjang string; backend harus mencocokkan ke `mahasiswa.npm` /
/// `dosen.nidn` lalu memeriksa role yang sesuai.
String normalizeIdentifier(String raw) => raw.trim().toLowerCase();

bool isEmailIdentifier(String identifier) => identifier.contains('@');

bool isNumericIdentifier(String identifier) =>
    RegExp(r'^[0-9]+$').hasMatch(identifier);
