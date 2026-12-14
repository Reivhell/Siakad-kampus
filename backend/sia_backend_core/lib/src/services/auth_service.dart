import 'dart:developer' as developer;

import '../auth/identifier.dart';
import '../auth/token_service.dart';
import '../exceptions/app_exception.dart';
import '../models/app_user.dart';
import '../repositories/contracts.dart';

class AuthService {
  AuthService({
    required AuthRepository repository,
    required TokenService tokens,
  }) : _repository = repository,
       _tokens = tokens;

  final AuthRepository _repository;
  final TokenService _tokens;

  Future<AuthResult> login(
    String identifier,
    String password, {
    String? ip,
    String? userAgent,
  }) async {
    final id = normalizeIdentifier(identifier);
    if (id.isEmpty || password.isEmpty) {
      throw const ValidationException(
        'Email, NPM, atau NIDN dan password wajib diisi.',
      );
    }
    if (!isEmailIdentifier(id) && !isNumericIdentifier(id)) {
      throw const ValidationException(
        'Gunakan email, NPM mahasiswa, atau NIDN dosen.',
      );
    }

    final user = await _repository.authenticate(id, password);
    if (user == null) {
      throw const UnauthorizedException('Kredensial salah.');
    }
    if (!user.aktif) {
      throw const ForbiddenException('Akun tidak aktif.');
    }

    try {
      await _repository.recordLogin(user.id, ip: ip, userAgent: userAgent);
    } on Exception catch (error, stackTrace) {
      // Audit login bersifat best-effort: kredensial yang valid tetap boleh
      // masuk walau tabel log sedang bermasalah.
      developer.log(
        'Gagal mencatat aktivitas login untuk ${user.id}',
        name: 'siakad.auth',
        error: error,
        stackTrace: stackTrace,
      );
    }
    return _tokens.issue(user);
  }

  Future<AppUser> me(String token) async {
    final claims = _tokens.verify(token);
    final user = await _repository.findById(claims.sub);
    if (user == null) {
      throw const UnauthorizedException('Pengguna tidak ditemukan.');
    }
    if (!user.aktif) {
      throw const ForbiddenException('Akun tidak aktif.');
    }
    return user;
  }

  TokenClaims verify(String token) => _tokens.verify(token);
}
