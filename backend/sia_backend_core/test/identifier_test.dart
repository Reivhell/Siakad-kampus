import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:test/test.dart';

void main() {
  group('identifier', () {
    test('normalisasi trim + lowercase', () {
      expect(
        normalizeIdentifier('  Admin@Kampus.AC.ID '),
        'admin@kampus.ac.id',
      );
      expect(normalizeIdentifier(' 2610010042 '), '2610010042');
    });

    test('email dikenali, angka bukan email', () {
      expect(isEmailIdentifier('admin@kampus.ac.id'), isTrue);
      expect(isEmailIdentifier('2610010042'), isFalse);
    });

    test('NPM dan NIDN sama-sama angka', () {
      expect(isNumericIdentifier('2610010042'), isTrue);
      expect(isNumericIdentifier('0012345678'), isTrue);
      expect(isNumericIdentifier('12ab'), isFalse);
    });
  });

  group('kebijakan login', () {
    test('identifier non-email/non-angka ditolak sebelum repository', () {
      final service = AuthService(
        repository: _RecordingAuthRepository(),
        tokens: TokenService('test-secret-0123456789-abcdefghijklmnop'),
      );
      expect(
        () => service.login('admin kampus', 'x'),
        throwsA(isA<ValidationException>()),
      );
    });

    test('NPM diteruskan apa adanya ke repository', () async {
      final repo = _RecordingAuthRepository(
        user: const AppUser(
          id: 'mhs-1',
          email: 'mhs@kampus.ac.id',
          namaLengkap: 'Mhs',
          roles: ['MAHASISWA'],
        ),
      );
      final service = AuthService(
        repository: repo,
        tokens: TokenService('test-secret-0123456789-abcdefghijklmnop'),
      );
      await service.login('2610010042', 'rahasia123');
      expect(repo.lastIdentifier, '2610010042');
    });

    test('email (dosen/mahasiswa) diteruskan ke repository', () async {
      final repo = _RecordingAuthRepository(
        user: const AppUser(
          id: 'dsn-1',
          email: 'dosen@kampus.ac.id',
          namaLengkap: 'Dosen',
          roles: ['DOSEN'],
        ),
      );
      final service = AuthService(
        repository: repo,
        tokens: TokenService('test-secret-0123456789-abcdefghijklmnop'),
      );
      final result = await service.login('  Dosen@Kampus.AC.ID ', 'rahasia123');
      expect(repo.lastIdentifier, 'dosen@kampus.ac.id');
      expect(result.user.roles, contains('DOSEN'));
    });

    test('kegagalan mencatat audit tidak menggagalkan login', () async {
      final service = AuthService(
        repository: _ThrowingAuditRepository(),
        tokens: TokenService('test-secret-0123456789-abcdefghijklmnop'),
      );
      final result = await service.login('admin@kampus.ac.id', 'rahasia123');
      expect(result.token, isNotEmpty);
    });
  });
}

class _RecordingAuthRepository implements AuthRepository {
  _RecordingAuthRepository({this.user});
  final AppUser? user;
  String? lastIdentifier;

  @override
  Future<AppUser?> authenticate(String identifier, String password) async {
    lastIdentifier = identifier;
    return password.isEmpty ? null : user;
  }

  @override
  Future<AppUser?> findById(String id) async => user;

  @override
  Future<void> recordLogin(
    String userId, {
    String? ip,
    String? userAgent,
  }) async {}
}

class _ThrowingAuditRepository implements AuthRepository {
  @override
  Future<AppUser?> authenticate(String identifier, String password) async {
    return const AppUser(
      id: 'admin-1',
      email: 'admin@kampus.ac.id',
      namaLengkap: 'Admin',
      roles: ['ADMIN'],
    );
  }

  @override
  Future<AppUser?> findById(String id) async => null;

  @override
  Future<void> recordLogin(String userId, {String? ip, String? userAgent}) {
    throw Exception('audit down');
  }
}
