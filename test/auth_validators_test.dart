import 'package:flutter_test/flutter_test.dart';

import 'package:siakad_kampus/auth/auth_validators.dart';

void main() {
  group('validateNpm', () {
    test('menerima 10 digit angka', () {
      expect(validateNpm('2610010042'), isNull);
      expect(validateNpm('  2610010042  '), isNull);
    });

    test('menolak kosong, huruf, dan panjang salah', () {
      expect(validateNpm(''), isNotNull);
      expect(validateNpm('   '), isNotNull);
      expect(validateNpm('261001004A'), contains('angka'));
      expect(validateNpm('12345'), contains('10 digit'));
      expect(validateNpm('123456789012'), contains('10 digit'));
    });
  });

  group('validateLoginPassword', () {
    test('menerima non-kosong, menolak kosong', () {
      expect(validateLoginPassword('x'), isNull);
      expect(validateLoginPassword(''), isNotNull);
    });
  });

  group('validateIdentifier', () {
    test('menerima email, NPM, dan NIDN', () {
      expect(validateIdentifier('admin@kampus.ac.id'), isNull);
      expect(validateIdentifier('2610010042'), isNull);
      expect(validateIdentifier('0012345678'), isNull);
      expect(validateIdentifier(' 0012345678 '), isNull);
    });

    test('menolak kosong, simbol, dan angka terlalu pendek', () {
      expect(validateIdentifier(''), isNotNull);
      expect(validateIdentifier('admin kampus'), isNotNull);
      expect(validateIdentifier('admin@'), isNotNull);
      expect(validateIdentifier('12345'), contains('8 digit'));
    });
  });
}
