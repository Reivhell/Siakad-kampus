import '../exceptions/app_exception.dart';
import '../models/app_user.dart';
import '../models/dosen.dart';
import '../models/dosen_akademik.dart';
import '../repositories/contracts.dart';
import '../rules/dosen_rules.dart';

final _uuidRe = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
  r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

// DISPENSASI ikut dikirim agar rekap tetap lengkap; repository menolak
// pemberian/penghapusan DISPENSASI oleh dosen (hanya admin yang boleh).
const _statusRekapDosen = {
  'HADIR',
  'IZIN',
  'SAKIT',
  'ALPHA',
  'DISPENSASI',
};
const _metodePresensi = {'LURING', 'DARING', 'HYBRID'};

/// Gerbang baca/tulis portal dosen: cek peran dan kepemilikan kelas/asuhan
/// di sini, bukan di widget atau route.
class DosenService {
  DosenService(this._repository);

  final DosenRepository _repository;

  // ------------------------------------------------------------------ baca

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

  // --------------------------------------------------------------- F3 presensi

  Future<PresensiKelas> presensiKelas(AppUser actor, String kelasId) async {
    _requireDosen(actor);
    final id = _requiredUuid(kelasId, 'kelasId');
    await _requireOwner(actor, id);
    return _repository.presensiKelas(actor, id);
  }

  Future<PertemuanPresensi> buatPertemuan(
    AppUser actor,
    String kelasId,
    CreatePertemuanInput input,
  ) async {
    _requireDosen(actor);
    final id = _requiredUuid(kelasId, 'kelasId');
    await _requireOwner(actor, id);
    final metode = input.metode.trim().toUpperCase();
    if (!_metodePresensi.contains(metode)) {
      throw const ValidationException('Metode harus LURING, DARING, atau HYBRID.');
    }
    final errMulai = validasiJam(input.jamMulai, 'jam_mulai');
    if (errMulai != null) throw ValidationException(errMulai);
    final errSelesai = validasiJam(input.jamSelesai, 'jam_selesai');
    if (errSelesai != null) throw ValidationException(errSelesai);
    if (input.jamMulai != null && input.jamSelesai != null) {
      if (_menit(input.jamSelesai!) <= _menit(input.jamMulai!)) {
        throw const ValidationException(
          'jam_selesai harus setelah jam_mulai.',
        );
      }
    }
    final topik = _nullableTrim(input.topik);
    if (topik != null && topik.length > 300) {
      throw const ValidationException('Topik maksimal 300 karakter.');
    }
    return _repository.buatPertemuan(
      actor,
      id,
      CreatePertemuanInput(
        tanggalPertemuan: input.tanggalPertemuan,
        topik: topik,
        metode: metode,
        jamMulai: _nullableTrim(input.jamMulai),
        jamSelesai: _nullableTrim(input.jamSelesai),
        idDosenPengajar: _nullableTrim(input.idDosenPengajar),
      ),
    );
  }

  Future<PertemuanPresensi> simpanRekap(
    AppUser actor,
    String presensiId,
    List<RekapInputItem> items,
  ) async {
    _requireDosen(actor);
    final id = _requiredUuid(presensiId, 'presensiId');
    if (!await _repository.ownsPresensi(actor, id)) {
      throw const ForbiddenException('Anda bukan pengampu kelas ini.');
    }
    if (items.isEmpty) {
      throw const ValidationException('Rekap presensi tidak boleh kosong.');
    }
    final seen = <String>{};
    final clean = <RekapInputItem>[];
    for (final it in items) {
      final krsId = _requiredUuid(it.krsId, 'krs_id');
      if (!seen.add(krsId)) {
        throw const ValidationException('Peserta duplikat dalam rekap.');
      }
      final status = it.status.trim().toUpperCase();
      if (!_statusRekapDosen.contains(status)) {
        throw ValidationException(
          'Status $status tidak diizinkan untuk dosen.',
        );
      }
      clean.add(
        RekapInputItem(
          krsId: krsId,
          status: status,
          keterangan: _nullableTrim(it.keterangan),
        ),
      );
    }
    return _repository.simpanRekap(actor, id, clean);
  }

  // ------------------------------------------------------------------ F4 nilai

  Future<NilaiKelas> nilaiKelas(AppUser actor, String kelasId) async {
    _requireDosen(actor);
    final id = _requiredUuid(kelasId, 'kelasId');
    await _requireOwner(actor, id);
    return _repository.nilaiKelas(actor, id);
  }

  Future<NilaiKelas> simpanNilai(
    AppUser actor,
    SimpanNilaiInput input,
  ) async {
    _requireDosen(actor);
    final kelasId = _requiredUuid(input.kelasId, 'kelasId');
    await _requireOwner(actor, kelasId);
    if (input.items.isEmpty) {
      throw const ValidationException('Daftar nilai tidak boleh kosong.');
    }
    final seen = <String>{};
    final rows = <NilaiRowUpdate>[];
    for (final item in input.items) {
      final krsId = _requiredUuid(item.krsId, 'krs_id');
      if (!seen.add(krsId)) {
        throw const ValidationException('Peserta duplikat dalam grid nilai.');
      }
      final tugas = _score(item.nilaiTugas, 'nilai_tugas');
      final uts = _score(item.nilaiUts, 'nilai_uts');
      final uas = _score(item.nilaiUas, 'nilai_uas');
      if (tugas == null && uts == null && uas == null) {
        throw const ValidationException(
          'Minimal satu komponen nilai harus diisi.',
        );
      }
      double? na;
      String? huruf;
      double? bobot;
      if (tugas != null && uts != null && uas != null) {
        na = weightedFinal(DosenThresholds.defaultWeights, {
          'tugas': tugas,
          'uts': uts,
          'uas': uas,
        });
        final grade = convertScore(na);
        huruf = grade.huruf;
        bobot = grade.bobot;
      }
      rows.add(
        NilaiRowUpdate(
          krsId: krsId,
          nilaiTugas: tugas,
          nilaiUts: uts,
          nilaiUas: uas,
          nilaiAkhir: na,
          hurufNilai: huruf,
          bobotNilai: bobot,
        ),
      );
    }
    return _repository.simpanNilai(actor, kelasId, rows);
  }

  Future<NilaiKelas> finalisasiNilai(AppUser actor, String kelasId) async {
    _requireDosen(actor);
    final id = _requiredUuid(kelasId, 'kelasId');
    await _requireOwner(actor, id);
    if (!await _repository.isPengampuUtama(actor, id)) {
      throw const ForbiddenException(
        'Hanya pengampu utama yang dapat memfinalisasi nilai.',
      );
    }
    final current = await _repository.nilaiKelas(actor, id);
    if (current.status == 'FINAL') {
      throw const ConflictException('Nilai kelas sudah difinalisasi.');
    }
    if (current.peserta.isEmpty) {
      throw const ValidationException(
        'Tidak ada peserta KRS AKTIF untuk difinalisasi.',
      );
    }
    final belum = current.peserta.where((p) => !p.lengkap).toList();
    if (belum.isNotEmpty) {
      final nama = belum.take(3).map((p) => p.namaLengkap).join(', ');
      throw ValidationException(
        'Nilai belum lengkap untuk ${belum.length} peserta: $nama.',
      );
    }
    return _repository.finalisasiNilai(actor, id);
  }

  // ------------------------------------------------------------------ F5 wali

  Future<WaliKrsAntrean> waliAntrean(AppUser actor) async {
    _requireDosen(actor);
    final plans = await _repository.waliKrsMenunggu(actor);
    return WaliKrsAntrean(items: plans.map(_validasiRencana).toList());
  }

  Future<void> putusKrs(
    AppUser actor,
    String npm, {
    required String periodeId,
    required bool setujui,
    String? catatan,
  }) async {
    _requireDosen(actor);
    final cleanNpm = npm.trim();
    if (cleanNpm.isEmpty) {
      throw const ValidationException('NPM wajib diisi.');
    }
    final periode = _requiredUuid(periodeId, 'periode_id');
    final note = _nullableTrim(catatan);
    if (!setujui && note == null) {
      throw const ValidationException('Catatan penolakan wajib diisi.');
    }
    if (!await _repository.isWali(actor, cleanNpm)) {
      throw const ForbiddenException(
        'Anda bukan dosen wali mahasiswa ini.',
      );
    }
    final plans = await _repository.waliKrsMenunggu(actor);
    WaliKrsPlan? plan;
    for (final p in plans) {
      if (p.npm == cleanNpm && p.periodeId == periode) {
        plan = p;
        break;
      }
    }
    if (plan == null) {
      throw const NotFoundException(
        'Tidak ada KRS menunggu persetujuan untuk mahasiswa ini.',
      );
    }
    if (setujui) {
      final item = _validasiRencana(plan);
      if (!item.canApprove) {
        throw ValidationException(
          'KRS tidak dapat disetujui: ${item.alasan.join(' ')}',
        );
      }
    }
    await _repository.putusKrs(
      actor,
      cleanNpm,
      periodeId: periode,
      setujui: setujui,
      catatan: note,
    );
  }

  Future<List<WaliAsuhan>> waliAsuhan(AppUser actor) async {
    _requireDosen(actor);
    final raw = await _repository.waliAsuhan(actor);
    return raw.map(_enrichAsuhan).toList();
  }

  Future<List<BimbinganEntry>> bimbingan(
    AppUser actor, {
    String? npm,
  }) async {
    _requireDosen(actor);
    final clean = _nullableTrim(npm);
    if (clean != null) {
      if (!await _repository.isWali(actor, clean)) {
        throw const ForbiddenException(
          'Anda bukan dosen wali mahasiswa ini.',
        );
      }
    }
    return _repository.bimbingan(actor, npm: clean);
  }

  Future<BimbinganEntry> catatBimbingan(
    AppUser actor,
    CatatBimbinganInput input,
  ) async {
    _requireDosen(actor);
    final npm = input.npm.trim();
    if (npm.isEmpty) {
      throw const ValidationException('NPM wajib diisi.');
    }
    final topik = input.topikBimbingan.trim();
    if (topik.isEmpty) {
      throw const ValidationException('Topik bimbingan wajib diisi.');
    }
    final catatan = input.catatanDosen.trim();
    if (catatan.isEmpty) {
      throw const ValidationException('Catatan dosen wajib diisi.');
    }
    final tanggal = input.tanggalKonsultasi;
    if (tanggal != null && tanggal.isAfter(DateTime.now())) {
      throw const ValidationException(
        'Tanggal konsultasi tidak boleh masa depan.',
      );
    }
    if (!await _repository.isWali(actor, npm)) {
      throw const ForbiddenException('Anda bukan dosen wali mahasiswa ini.');
    }
    return _repository.catatBimbingan(
      actor,
      CatatBimbinganInput(
        npm: npm,
        topikBimbingan: topik,
        catatanDosen: catatan,
        solusiRekomendasi: _nullableTrim(input.solusiRekomendasi),
        tanggalKonsultasi: tanggal,
      ),
    );
  }

  // -------------------------------------------------------------- F6 pantauan

  Future<PantauanDosen> pantauan(
    AppUser actor, {
    String? periode,
  }) async {
    _requireDosen(actor);
    final raw = await _repository.pantauanRaw(
      actor,
      periodeId: _uuid(periode, 'periode'),
    );
    final asuhan = raw.asuhan.map(_enrichAsuhan).toList();
    final asuhanByNpm = {for (final a in asuhan) a.npm: a};

    final acc = <String, _PerhatianAcc>{};
    _PerhatianAcc at(String npm, String nama) =>
        acc.putIfAbsent(npm, () => _PerhatianAcc(npm, nama));

    for (final row in raw.kehadiran) {
      if (row.total <= 0) continue;
      final e = evaluateUas(
        total: row.total,
        hadir: row.hadir,
        dispensasi: row.dispensasi,
      );
      final item = at(row.npm, row.nama);
      if (!item.konteks.contains(row.kodeKelas)) {
        item.konteks.add(row.kodeKelas);
      }
      if (row.npm == asuhanByNpm[row.npm]?.npm &&
          !item.konteks.contains('Asuhan')) {
        // Konteks asuhan ditandai saat iterasi asuhan di bawah.
      }
      if (!e.eligible) {
        item.sinyal.add('Hadir ${e.percentage.toStringAsFixed(0)}%');
        item.jenis = item.jenis == null || item.jenis == 'kehadiran'
            ? 'kehadiran'
            : item.jenis;
        item.tingkat = item.tingkat < 1 ? 1 : item.tingkat;
        item.kelasId ??= row.kelasId;
      }
    }

    for (final a in asuhan) {
      final sp = a.spLevel;
      final ips = a.ipsTerakhir;
      final terpantau =
          (ips != null && ips < DosenThresholds.atRiskIps) || sp != null;
      if (!terpantau) continue;
      final item = at(a.npm, a.nama);
      if (!item.konteks.contains('Asuhan')) item.konteks.add('Asuhan');
      if (ips != null && ips < DosenThresholds.atRiskIps) {
        item.sinyal.add('IPS ${ips.toStringAsFixed(2)}');
        item.jenis ??= 'ips';
        item.tingkat = [item.tingkat, 2].reduce((a, b) => a > b ? a : b);
      }
      if (sp != null) {
        item.sinyal.add(sp);
        final spTingkat = switch (sp) {
          'SP-3' => 4,
          'SP-2' => 3,
          _ => 2,
        };
        item.jenis = 'sp';
        item.tingkat = [item.tingkat, spTingkat].reduce((a, b) => a > b ? a : b);
      }
    }

    final perhatian = acc.values
        .where((e) => e.sinyal.isNotEmpty)
        .map(
          (e) => PerhatianItem(
            npm: e.npm,
            nama: e.nama,
            konteks: e.konteks,
            sinyal: e.sinyal,
            jenis: e.jenis ?? 'kehadiran',
            kelasId: e.kelasId,
            tingkat: e.tingkat,
          ),
        )
        .toList();
    perhatian.sort((a, b) {
      final t = b.tingkat.compareTo(a.tingkat);
      return t != 0 ? t : a.nama.compareTo(b.nama);
    });

    final dist = <String, _DistribusiAcc>{};
    for (final row in raw.nilai) {
      final d = dist.putIfAbsent(
        row.kelasId,
        () => _DistribusiAcc(
          row.kelasId,
          row.kodeKelas,
          row.namaMk,
        ),
      );
      d.sementara = d.sementara || !row.sudahFinal;
      if (row.huruf != null) {
        d.distribusi.update(
          row.huruf!,
          (v) => v + 1,
          ifAbsent: () => 1,
        );
        d.terisi++;
      }
    }
    final distribusi = dist.values
        .map(
          (d) => DistribusiKelas(
            kelasId: d.kelasId,
            kodeKelas: d.kodeKelas,
            namaMk: d.namaMk,
            sementara: d.sementara,
            distribusi: {
              for (final h in const ['A', 'AB', 'B', 'BC', 'C', 'D', 'E'])
                h: d.distribusi[h] ?? 0,
            },
            terisi: d.terisi,
          ),
        )
        .toList()
      ..sort((a, b) => a.kodeKelas.compareTo(b.kodeKelas));

    return PantauanDosen(
      perhatian: perhatian,
      distribusi: distribusi,
      asuhan: asuhan,
    );
  }

  // ---------------------------------------------------------------- helpers

  WaliAsuhan _enrichAsuhan(WaliAsuhan raw) {
    final sp = spLevel(
      ipsHistory: raw.ipsHistory,
      semester: raw.semester,
      totalSks: raw.totalSks,
      hasProposal: raw.hasProposal,
    );
    return raw.withSpLevel(sp);
  }

  WaliKrsItem _validasiRencana(WaliKrsPlan plan) {
    final totalSks = plan.rows.fold<int>(0, (sum, r) => sum + r.sks);
    final plafon = hitungPlafonSks(
      semester: plan.semester,
      ips: plan.ipsLalu,
    );
    final kodeKelas = {
      for (final r in plan.rows) r.kelasId: r.kodeKelas,
    };
    final kelasJadwal = <String, List<(String, String, String)>>{
      for (final r in plan.rows)
        r.kelasId: [
          for (final j in r.jadwal)
            (j.hari.toString(), j.jamMulai, j.jamSelesai),
        ],
    };
    final bentrok = cekBentrokRencana(
      kodeKelas: kodeKelas,
      kelasJadwal: kelasJadwal,
    );
    final alasan = <String>[];
    if (plan.rows.isEmpty) alasan.add('Rencana KRS kosong.');
    if (totalSks > plafon) {
      alasan.add(
        'Total $totalSks SKS melebihi plafon $plafon SKS.',
      );
    }
    for (final b in bentrok) {
      alasan.add('Jadwal bentrok: $b.');
    }
    return WaliKrsItem(
      npm: plan.npm,
      namaLengkap: plan.namaLengkap,
      prodi: plan.prodi,
      periodeId: plan.periodeId,
      periodeNama: plan.periodeNama,
      semester: plan.semester,
      ipsLalu: plan.ipsLalu,
      totalSks: totalSks,
      plafonSks: plafon,
      bentrok: bentrok,
      alasan: alasan,
      canApprove: alasan.isEmpty,
      rows: plan.rows,
    );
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

  double? _score(double? value, String field) {
    if (value == null) return null;
    if (value.isNaN ||
        value.isInfinite ||
        value < DosenThresholds.scoreMin ||
        value > DosenThresholds.scoreMax) {
      throw ValidationException('$field harus di antara 0 dan 100.');
    }
    return value;
  }

  static String? _nullableTrim(String? v) {
    final t = v?.trim();
    return t == null || t.isEmpty ? null : t;
  }

  static int _menit(String hhmm) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hhmm.trim());
    if (m == null) return 0;
    return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
  }
}

class _PerhatianAcc {
  _PerhatianAcc(this.npm, this.nama);
  final String npm;
  final String nama;
  final List<String> konteks = [];
  final List<String> sinyal = [];
  String? jenis;
  String? kelasId;
  int tingkat = 0;
}

class _DistribusiAcc {
  _DistribusiAcc(this.kelasId, this.kodeKelas, this.namaMk);
  final String kelasId;
  final String kodeKelas;
  final String namaMk;
  bool sementara = false;
  int terisi = 0;
  final Map<String, int> distribusi = {};
}
