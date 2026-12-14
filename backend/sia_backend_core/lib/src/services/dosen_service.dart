import '../exceptions/app_exception.dart';
import '../models/app_user.dart';
import '../models/dosen.dart';
import '../repositories/contracts.dart';

final _uuidRe = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// Gerbang baca portal dosen: cek peran dan kepemilikan kelas di sini,
/// bukan di widget atau route.
class DosenService {
  DosenService(this._repository);

  final DosenRepository _repository;

  Future<DosenDashboard> dashboard(AppUser actor, {String? periode}) {
    _requireDosen(actor);
    return _repository.dashboard(actor, periodeId: _uuid(periode, 'periode'));
  }

  Future<DosenKelas> kelas(AppUser actor, {String? periode}) {
    _requireDosen(actor);
    return _repository.kelas(actor, periodeId: _uuid(periode, 'periode'));
  }

  Future<List<PesertaKelas>> peserta(AppUser actor, String kelasId) async {
    _requireDosen(actor);
    final id = _requiredUuid(kelasId, 'kelasId');
    await _requireOwner(actor, id);
    return _repository.peserta(actor, id);
  }

  Future<List<JadwalMengajar>> jadwalKelas(
    AppUser actor,
    String kelasId,
  ) async {
    _requireDosen(actor);
    final id = _requiredUuid(kelasId, 'kelasId');
    await _requireOwner(actor, id);
    return _repository.jadwal(actor, kelasId: id);
  }

  Future<void> _requireOwner(AppUser actor, String kelasId) async {
    if (!await _repository.ownsKelas(actor, kelasId)) {
      throw const ForbiddenException('Anda bukan pengampu kelas ini.');
    }
  }

  void _requireDosen(AppUser actor) {
    if (!actor.roles.contains('DOSEN')) throw const ForbiddenException();
  }

  String? _uuid(String? value, String field) {
    final trimmed = value?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (!_uuidRe.hasMatch(trimmed)) {
      throw ValidationException('Format $field tidak valid.');
    }
    return trimmed;
  }

  String _requiredUuid(String value, String field) {
    final parsed = _uuid(value, field);
    if (parsed == null) {
      throw ValidationException('$field wajib diisi.');
    }
    return parsed;
  }
}
