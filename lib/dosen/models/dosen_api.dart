import '../../shared/api_client.dart';

/// DTO portal dosen F3–F6 yang diparse dari respons JSON backend.
///
/// Parser sengaja ketat: objek kosong/rusak melempar [FormatException] agar
/// halaman dapat jatuh ke data seed (mode demo/test) tanpa exception bocor.

Map<String, dynamic> _map(Object? v) {
  if (v is Map) return v.map((k, val) => MapEntry(k.toString(), val));
  throw const FormatException('Objek JSON tidak valid.');
}

List<dynamic> _list(Object? v) {
  if (v is List) return v;
  throw const FormatException('Array JSON tidak valid.');
}

String _str(Object? v, {String fallback = ''}) =>
    v == null ? fallback : v.toString();

double? _doubleOrNull(Object? v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString());
}

double _double(Object? v, [double fallback = 0]) =>
    _doubleOrNull(v) ?? fallback;

int _int(Object? v, [int fallback = 0]) {
  if (v is num) return v.toInt();
  return int.tryParse(v?.toString() ?? '') ?? fallback;
}

bool _bool(Object? v, [bool fallback = false]) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  return fallback;
}

DateTime _date(Object? v) {
  if (v is DateTime) return v;
  final parsed = DateTime.tryParse(v?.toString() ?? '');
  if (parsed == null) throw const FormatException('Tanggal tidak valid.');
  return parsed;
}

DateTime? _dateOrNull(Object? v) =>
    v == null ? null : DateTime.tryParse(v.toString());

// ----------------------------------------------------------------- dashboard

class ApiDosenProfile {
  const ApiDosenProfile({
    required this.nidn,
    required this.nama,
    required this.prodi,
    required this.status,
  });
  final String nidn;
  final String nama;
  final String prodi;
  final String status;

  factory ApiDosenProfile.fromJson(Map<String, dynamic> j) => ApiDosenProfile(
    nidn: _str(j['nidn']),
    nama: _str(j['nama_lengkap']),
    prodi: _str(j['prodi'], fallback: '-'),
    status: _str(j['status'], fallback: 'AKTIF'),
  );
}

class ApiKelas {
  const ApiKelas({
    required this.id,
    required this.kode,
    required this.namaMk,
    required this.sks,
    required this.kapasitas,
    required this.terdaftar,
    required this.krsDraft,
    required this.krsMenunggu,
    required this.pengampuUtama,
    required this.pesertaAktif,
    required this.pertemuan,
    required this.nilaiStatus,
    required this.nilaiTerisi,
    required this.nilaiPeserta,
  });
  final String id;
  final String kode;
  final String namaMk;
  final int sks;
  final int kapasitas;
  final int terdaftar;
  final int krsDraft;
  final int krsMenunggu;
  final bool pengampuUtama;
  final int pesertaAktif;
  final int pertemuan;
  final String nilaiStatus;
  final int nilaiTerisi;
  final int nilaiPeserta;

  factory ApiKelas.fromJson(Map<String, dynamic> j) {
    final id = _str(j['id']);
    if (id.isEmpty) throw const FormatException('Kelas tanpa id.');
    return ApiKelas(
      id: id,
      kode: _str(j['kode']),
      namaMk: _str(j['nama_mk'], fallback: '-'),
      sks: _int(j['sks']),
      kapasitas: _int(j['kapasitas']),
      terdaftar: _int(j['terdaftar']),
      krsDraft: _int(j['krs_draft']),
      krsMenunggu: _int(j['krs_menunggu']),
      pengampuUtama: _bool(j['pengampu_utama']),
      pesertaAktif: _int(j['peserta_aktif']),
      pertemuan: _int(j['pertemuan']),
      nilaiStatus: _str(j['nilai_status'], fallback: 'KOSONG'),
      nilaiTerisi: _int(j['nilai_terisi']),
      nilaiPeserta: _int(j['nilai_peserta']),
    );
  }
}

class ApiJadwal {
  const ApiJadwal({
    required this.kelasId,
    required this.kelasKode,
    required this.namaMk,
    required this.hari,
    required this.jamMulai,
    required this.jamSelesai,
    required this.ruang,
  });
  final String kelasId;
  final String kelasKode;
  final String namaMk;
  final int hari;
  final String jamMulai;
  final String jamSelesai;
  final String? ruang;

  factory ApiJadwal.fromJson(Map<String, dynamic> j) => ApiJadwal(
    kelasId: _str(j['kelas_id']),
    kelasKode: _str(j['kelas_kode']),
    namaMk: _str(j['nama_mk']),
    hari: _int(j['hari']),
    jamMulai: _str(j['jam_mulai']),
    jamSelesai: _str(j['jam_selesai']),
    ruang: j['ruang'] as String?,
  );
}

class ApiPeserta {
  const ApiPeserta({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.statusKrs,
  });
  final String npm;
  final String nama;
  final String prodi;
  final String statusKrs;

  factory ApiPeserta.fromJson(Map<String, dynamic> j) => ApiPeserta(
    npm: _str(j['npm']),
    nama: _str(j['nama_lengkap'], fallback: '-'),
    prodi: _str(j['prodi'], fallback: '-'),
    statusKrs: _str(j['status_krs'], fallback: 'AKTIF'),
  );
}

class ApiPesertaKelas {
  const ApiPesertaKelas({required this.kelasId, required this.items});
  final String kelasId;
  final List<ApiPeserta> items;

  factory ApiPesertaKelas.fromJson(Object? raw) {
    final j = _map(raw);
    if (j['items'] is! List) {
      throw const FormatException('Peserta kelas tidak lengkap.');
    }
    return ApiPesertaKelas(
      kelasId: _str(j['kelas_id']),
      items: _list(j['items']).map((e) => ApiPeserta.fromJson(_map(e))).toList(),
    );
  }
}

class ApiDashboard {
  const ApiDashboard({
    required this.profile,
    required this.periodeId,
    required this.periodeNama,
    required this.kelas,
    required this.jadwal,
    required this.totalSks,
    required this.totalPesertaAktif,
    required this.kelasBelumFinal,
  });
  final ApiDosenProfile? profile;
  final String? periodeId;
  final String periodeNama;
  final List<ApiKelas> kelas;
  final List<ApiJadwal> jadwal;
  final int totalSks;
  final int totalPesertaAktif;
  final int kelasBelumFinal;

  factory ApiDashboard.fromJson(Object? raw) {
    final j = _map(raw);
    if (!j.containsKey('kelas') || !j.containsKey('periode')) {
      throw const FormatException('Dashboard tidak lengkap.');
    }
    final periode = _map(j['periode']);
    final profilRaw = j['profil'];
    return ApiDashboard(
      profile: profilRaw == null
          ? null
          : ApiDosenProfile.fromJson(_map(profilRaw)),
      periodeId: periode['id'] as String?,
      periodeNama: _str(periode['nama'], fallback: 'Periode aktif'),
      kelas: _list(j['kelas'])
          .map((e) => ApiKelas.fromJson(_map(e)))
          .toList(),
      jadwal: _list(j['jadwal']).map((e) => ApiJadwal.fromJson(_map(e))).toList(),
      totalSks: _int(j['total_sks']),
      totalPesertaAktif: _int(j['total_peserta_aktif']),
      kelasBelumFinal: _int(j['kelas_belum_final']),
    );
  }
}

// ------------------------------------------------------------------ presensi

class ApiRekapItem {
  const ApiRekapItem({
    required this.krsId,
    required this.npm,
    required this.namaLengkap,
    required this.status,
    this.keterangan,
  });
  final String krsId;
  final String npm;
  final String namaLengkap;
  final String status;
  final String? keterangan;

  factory ApiRekapItem.fromJson(Map<String, dynamic> j) => ApiRekapItem(
    krsId: _str(j['krs_id']),
    npm: _str(j['npm']),
    namaLengkap: _str(j['nama_lengkap'], fallback: '-'),
    status: _str(j['status'], fallback: 'ALPHA'),
    keterangan: j['keterangan'] as String?,
  );
}

class ApiPertemuan {
  const ApiPertemuan({
    required this.id,
    required this.kelasId,
    required this.pertemuanKe,
    required this.tanggal,
    this.topik,
    this.metode = 'LURING',
    this.idDosenPengajar,
    this.jamMulai,
    this.jamSelesai,
    this.rekap = const [],
  });
  final String id;
  final String kelasId;
  final int pertemuanKe;
  final DateTime tanggal;
  final String? topik;
  final String metode;
  final String? idDosenPengajar;
  final String? jamMulai;
  final String? jamSelesai;
  final List<ApiRekapItem> rekap;

  bool get sudahTercatat => rekap.isNotEmpty;

  factory ApiPertemuan.fromJson(Map<String, dynamic> j) => ApiPertemuan(
    id: _str(j['id']),
    kelasId: _str(j['kelas_id']),
    pertemuanKe: _int(j['pertemuan_ke']),
    tanggal: _date(j['tanggal_pertemuan']),
    topik: j['topik'] as String?,
    metode: _str(j['metode'], fallback: 'LURING'),
    idDosenPengajar: j['id_dosen_pengajar'] as String?,
    jamMulai: j['jam_mulai'] as String?,
    jamSelesai: j['jam_selesai'] as String?,
    rekap: j['rekap'] == null
        ? const []
        : _list(j['rekap']).map((e) => ApiRekapItem.fromJson(_map(e))).toList(),
  );
}

class ApiPresensiKelas {
  const ApiPresensiKelas({required this.kelasId, required this.items});
  final String kelasId;
  final List<ApiPertemuan> items;

  factory ApiPresensiKelas.fromJson(Object? raw) {
    final j = _map(raw);
    if (!j.containsKey('items')) {
      throw const FormatException('Presensi tidak lengkap.');
    }
    return ApiPresensiKelas(
      kelasId: _str(j['kelas_id']),
      items: _list(j['items']).map((e) => ApiPertemuan.fromJson(_map(e))).toList(),
    );
  }
}

// --------------------------------------------------------------------- nilai

class ApiNilaiPeserta {
  const ApiNilaiPeserta({
    required this.krsId,
    required this.npm,
    required this.namaLengkap,
    this.nilaiTugas,
    this.nilaiUts,
    this.nilaiUas,
    this.nilaiAkhir,
    this.hurufNilai,
    this.bobotNilai,
    this.sudahFinal = false,
  });
  final String krsId;
  final String npm;
  final String namaLengkap;
  final double? nilaiTugas;
  final double? nilaiUts;
  final double? nilaiUas;
  final double? nilaiAkhir;
  final String? hurufNilai;
  final double? bobotNilai;
  final bool sudahFinal;

  bool get lengkap =>
      nilaiTugas != null && nilaiUts != null && nilaiUas != null;

  factory ApiNilaiPeserta.fromJson(Map<String, dynamic> j) => ApiNilaiPeserta(
    krsId: _str(j['krs_id']),
    npm: _str(j['npm']),
    namaLengkap: _str(j['nama_lengkap'], fallback: '-'),
    nilaiTugas: _doubleOrNull(j['nilai_tugas']),
    nilaiUts: _doubleOrNull(j['nilai_uts']),
    nilaiUas: _doubleOrNull(j['nilai_uas']),
    nilaiAkhir: _doubleOrNull(j['nilai_akhir']),
    hurufNilai: j['huruf_nilai'] as String?,
    bobotNilai: _doubleOrNull(j['bobot_nilai']),
    sudahFinal: _bool(j['sudah_final']),
  );
}

class ApiNilaiKelas {
  const ApiNilaiKelas({
    required this.kelasId,
    required this.kodeKelas,
    required this.namaMk,
    required this.sks,
    required this.pengampuUtama,
    required this.status,
    required this.bobot,
    required this.peserta,
    this.periodeId,
  });
  final String kelasId;
  final String kodeKelas;
  final String namaMk;
  final int sks;
  final bool pengampuUtama;
  final String status;
  final Map<String, double> bobot;
  final List<ApiNilaiPeserta> peserta;
  final String? periodeId;

  bool get semuaLengkap =>
      peserta.isNotEmpty && peserta.every((p) => p.lengkap);
  bool get sudahFinal => status == 'FINAL';

  Map<String, int> get distribusi {
    final out = <String, int>{
      for (final h in const ['A', 'AB', 'B', 'BC', 'C', 'D', 'E']) h: 0,
    };
    for (final p in peserta) {
      final h = p.hurufNilai;
      if (h != null && out.containsKey(h)) out[h] = out[h]! + 1;
    }
    return out;
  }

  double? get rataRata {
    final nilai = peserta
        .map((p) => p.nilaiAkhir)
        .whereType<double>()
        .toList();
    if (nilai.isEmpty) return null;
    final sum = nilai.fold(0.0, (a, b) => a + b);
    return double.parse((sum / nilai.length).toStringAsFixed(2));
  }

  factory ApiNilaiKelas.fromJson(Object? raw) {
    final j = _map(raw);
    if (!j.containsKey('peserta') || !j.containsKey('kode_kelas')) {
      throw const FormatException('Nilai kelas tidak lengkap.');
    }
    final bobotRaw = j['bobot'] is Map ? _map(j['bobot']) : null;
    return ApiNilaiKelas(
      kelasId: _str(j['kelas_id']),
      kodeKelas: _str(j['kode_kelas']),
      namaMk: _str(j['nama_mk'], fallback: '-'),
      sks: _int(j['sks']),
      pengampuUtama: _bool(j['pengampu_utama']),
      status: _str(j['status'], fallback: 'KOSONG'),
      bobot: bobotRaw == null
          ? const {'tugas': 20, 'uts': 30, 'uas': 50}
          : {
              for (final e in bobotRaw.entries) e.key: _double(e.value),
            },
      peserta: _list(j['peserta'])
          .map((e) => ApiNilaiPeserta.fromJson(_map(e)))
          .toList(),
      periodeId: j['periode_id'] as String?,
    );
  }
}

// ---------------------------------------------------------------------- wali

class ApiWaliRow {
  const ApiWaliRow({
    required this.krsId,
    required this.kelasId,
    required this.kodeKelas,
    required this.namaMk,
    required this.sks,
    required this.status,
    required this.jadwalHari,
  });
  final String krsId;
  final String kelasId;
  final String kodeKelas;
  final String namaMk;
  final int sks;
  final String status;
  final List<int> jadwalHari;

  factory ApiWaliRow.fromJson(Map<String, dynamic> j) => ApiWaliRow(
    krsId: _str(j['krs_id']),
    kelasId: _str(j['kelas_id']),
    kodeKelas: _str(j['kode_kelas']),
    namaMk: _str(j['nama_mk'], fallback: '-'),
    sks: _int(j['sks']),
    status: _str(j['status']),
    jadwalHari: j['jadwal_hari'] is List
        ? _list(j['jadwal_hari']).map((e) => _int(e)).toList()
        : const [],
  );
}

class ApiWaliItem {
  const ApiWaliItem({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.periodeId,
    required this.periodeNama,
    required this.semester,
    required this.ipsLalu,
    required this.totalSks,
    required this.plafonSks,
    required this.bentrok,
    required this.alasan,
    required this.canApprove,
    required this.rows,
  });
  final String npm;
  final String nama;
  final String prodi;
  final String periodeId;
  final String? periodeNama;
  final int semester;
  final double? ipsLalu;
  final int totalSks;
  final int plafonSks;
  final List<String> bentrok;
  final List<String> alasan;
  final bool canApprove;
  final List<ApiWaliRow> rows;

  factory ApiWaliItem.fromJson(Map<String, dynamic> j) => ApiWaliItem(
    npm: _str(j['npm']),
    nama: _str(j['nama_lengkap'], fallback: '-'),
    prodi: _str(j['prodi'], fallback: '-'),
    periodeId: _str(j['periode_id']),
    periodeNama: j['periode'] as String?,
    semester: _int(j['semester']),
    ipsLalu: _doubleOrNull(j['ips_lalu']),
    totalSks: _int(j['total_sks']),
    plafonSks: _int(j['plafon_sks']),
    bentrok: (j['bentrok'] is List)
        ? _list(j['bentrok']).map((e) => e.toString()).toList()
        : const [],
    alasan: (j['alasan'] is List)
        ? _list(j['alasan']).map((e) => e.toString()).toList()
        : const [],
    canApprove: _bool(j['can_approve']),
    rows: (j['items'] is List)
        ? _list(j['items']).map((e) => ApiWaliRow.fromJson(_map(e))).toList()
        : const [],
  );
}

class ApiWaliKrs {
  const ApiWaliKrs({required this.items});
  final List<ApiWaliItem> items;

  factory ApiWaliKrs.fromJson(Object? raw) {
    final j = _map(raw);
    if (j['items'] is! List) {
      throw const FormatException('Antrean wali tidak lengkap.');
    }
    return ApiWaliKrs(
      items: _list(j['items']).map((e) => ApiWaliItem.fromJson(_map(e))).toList(),
    );
  }
}

class ApiWaliAsuhan {
  const ApiWaliAsuhan({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.semester,
    required this.totalSks,
    required this.ipsHistory,
    this.spLevel,
    this.status = 'AKTIF',
    this.bimbinganTerakhir,
  });
  final String npm;
  final String nama;
  final String prodi;
  final int semester;
  final int totalSks;
  final List<double> ipsHistory;
  final String? spLevel;
  final String status;
  final DateTime? bimbinganTerakhir;

  double? get ipsTerakhir =>
      ipsHistory.isEmpty ? null : ipsHistory.last;

  factory ApiWaliAsuhan.fromJson(Map<String, dynamic> j) => ApiWaliAsuhan(
    npm: _str(j['npm']),
    nama: _str(j['nama_lengkap'], fallback: '-'),
    prodi: _str(j['prodi'], fallback: '-'),
    semester: _int(j['semester']),
    totalSks: _int(j['total_sks']),
    ipsHistory: (j['ips_history'] is List)
        ? _list(j['ips_history']).map((e) => _double(e)).toList()
        : const [],
    spLevel: j['sp_level'] as String?,
    status: _str(j['status'], fallback: 'AKTIF'),
    bimbinganTerakhir: _dateOrNull(j['bimbingan_terakhir']),
  );
}

class ApiWaliAsuhanList {
  const ApiWaliAsuhanList({required this.items, required this.antrean});
  final List<ApiWaliAsuhan> items;
  final int antrean;

  factory ApiWaliAsuhanList.fromJson(Object? raw) {
    final j = _map(raw);
    if (j['items'] is! List) {
      throw const FormatException('Asuhan tidak lengkap.');
    }
    return ApiWaliAsuhanList(
      items: _list(j['items']).map((e) => ApiWaliAsuhan.fromJson(_map(e))).toList(),
      antrean: _int(j['antrean']),
    );
  }
}

class ApiBimbingan {
  const ApiBimbingan({
    required this.id,
    required this.npm,
    required this.namaMahasiswa,
    required this.tanggal,
    required this.topik,
    required this.catatan,
    this.solusi,
  });
  final String id;
  final String npm;
  final String namaMahasiswa;
  final DateTime tanggal;
  final String topik;
  final String catatan;
  final String? solusi;

  factory ApiBimbingan.fromJson(Map<String, dynamic> j) => ApiBimbingan(
    id: _str(j['id']),
    npm: _str(j['npm']),
    namaMahasiswa: _str(j['nama_mahasiswa'], fallback: '-'),
    tanggal: _date(j['tanggal_konsultasi']),
    topik: _str(j['topik_bimbingan']),
    catatan: _str(j['catatan_dosen']),
    solusi: j['solusi_rekomendasi'] as String?,
  );
}

class ApiBimbinganList {
  const ApiBimbinganList({required this.items});
  final List<ApiBimbingan> items;

  factory ApiBimbinganList.fromJson(Object? raw) {
    final j = _map(raw);
    if (j['items'] is! List) {
      throw const FormatException('Bimbingan tidak lengkap.');
    }
    return ApiBimbinganList(
      items: _list(j['items'])
          .map((e) => ApiBimbingan.fromJson(_map(e)))
          .toList(),
    );
  }
}

// ------------------------------------------------------------------ pantauan

class ApiPerhatian {
  const ApiPerhatian({
    required this.npm,
    required this.nama,
    required this.konteks,
    required this.sinyal,
    required this.jenis,
    this.kelasId,
    this.tingkat = 1,
  });
  final String npm;
  final String nama;
  final List<String> konteks;
  final List<String> sinyal;
  final String jenis;
  final String? kelasId;
  final int tingkat;

  factory ApiPerhatian.fromJson(Map<String, dynamic> j) => ApiPerhatian(
    npm: _str(j['npm']),
    nama: _str(j['nama'], fallback: '-'),
    konteks: (j['konteks'] is List)
        ? _list(j['konteks']).map((e) => e.toString()).toList()
        : const [],
    sinyal: (j['sinyal'] is List)
        ? _list(j['sinyal']).map((e) => e.toString()).toList()
        : const [],
    jenis: _str(j['jenis'], fallback: 'kehadiran'),
    kelasId: j['kelas_id'] as String?,
    tingkat: _int(j['tingkat'], 1),
  );
}

class ApiDistribusiKelas {
  const ApiDistribusiKelas({
    required this.kelasId,
    required this.kodeKelas,
    required this.namaMk,
    required this.sementara,
    required this.distribusi,
    required this.terisi,
  });
  final String kelasId;
  final String kodeKelas;
  final String namaMk;
  final bool sementara;
  final Map<String, int> distribusi;
  final int terisi;

  factory ApiDistribusiKelas.fromJson(Map<String, dynamic> j) {
    final d = j['distribusi'] is Map ? _map(j['distribusi']) : const {};
    return ApiDistribusiKelas(
      kelasId: _str(j['kelas_id']),
      kodeKelas: _str(j['kode_kelas']),
      namaMk: _str(j['nama_mk'], fallback: '-'),
      sementara: _bool(j['sementara']),
      distribusi: {
        for (final h in const ['A', 'AB', 'B', 'BC', 'C', 'D', 'E'])
          h: _int(d[h]),
      },
      terisi: _int(j['terisi']),
    );
  }
}

class ApiPantauan {
  const ApiPantauan({
    required this.perhatian,
    required this.distribusi,
    required this.asuhan,
  });
  final List<ApiPerhatian> perhatian;
  final List<ApiDistribusiKelas> distribusi;
  final List<ApiWaliAsuhan> asuhan;

  factory ApiPantauan.fromJson(Object? raw) {
    final j = _map(raw);
    if (j['perhatian'] is! List || j['distribusi'] is! List) {
      throw const FormatException('Pantauan tidak lengkap.');
    }
    return ApiPantauan(
      perhatian: _list(j['perhatian'])
          .map((e) => ApiPerhatian.fromJson(_map(e)))
          .toList(),
      distribusi: _list(j['distribusi'])
          .map((e) => ApiDistribusiKelas.fromJson(_map(e)))
          .toList(),
      asuhan: (j['asuhan'] is List)
          ? _list(j['asuhan'])
                .map((e) => ApiWaliAsuhan.fromJson(_map(e)))
                .toList()
          : const [],
    );
  }
}

// --------------------------------------------------------------------- client

/// Pembungkus endpoint `/api/v1/dosen/*`.
class DosenApi {
  const DosenApi(this._client);
  final ApiClient _client;

  Future<ApiDashboard> dashboard({String? periode}) async {
    final q = periode == null ? '' : '?periode=$periode';
    return ApiDashboard.fromJson(await _client.getJson('/api/v1/dosen/dashboard$q'));
  }

  Future<ApiPesertaKelas> pesertaKelas(String kelasId) async =>
      ApiPesertaKelas.fromJson(
        await _client.getJson('/api/v1/dosen/kelas/$kelasId/peserta'),
      );

  Future<ApiPresensiKelas> presensiKelas(String kelasId) async =>
      ApiPresensiKelas.fromJson(
        await _client.getJson('/api/v1/dosen/presensi?kelas_id=$kelasId'),
      );

  Future<ApiPertemuan> buatPertemuan({
    required String kelasId,
    required DateTime tanggal,
    String? topik,
    String metode = 'LURING',
    String? jamMulai,
    String? jamSelesai,
    String? idDosenPengajar,
  }) async {
    final raw = await _client.postJson('/api/v1/dosen/presensi', {
      'kelas_id': kelasId,
      'tanggal_pertemuan': _isoDate(tanggal),
      'topik': topik,
      'metode': metode,
      'jam_mulai': jamMulai,
      'jam_selesai': jamSelesai,
      'id_dosen_pengajar': idDosenPengajar,
    });
    return ApiPertemuan.fromJson(_map(raw));
  }

  Future<ApiPertemuan> simpanRekap(
    String presensiId,
    List<Map<String, Object?>> items,
  ) async {
    final raw = await _client.putJson(
      '/api/v1/dosen/presensi/$presensiId/rekap',
      {'items': items},
    );
    return ApiPertemuan.fromJson(_map(raw));
  }

  Future<ApiNilaiKelas> nilaiKelas(String kelasId) async =>
      ApiNilaiKelas.fromJson(
        await _client.getJson('/api/v1/dosen/nilai?kelas_id=$kelasId'),
      );

  Future<ApiNilaiKelas> simpanNilai({
    required String kelasId,
    required List<Map<String, Object?>> items,
  }) async => ApiNilaiKelas.fromJson(
    await _client.putJson('/api/v1/dosen/nilai', {
      'kelas_id': kelasId,
      'items': items,
    }),
  );

  Future<ApiNilaiKelas> finalisasiNilai(String kelasId) async =>
      ApiNilaiKelas.fromJson(
        await _client.postJson('/api/v1/dosen/nilai/finalisasi', {
          'kelas_id': kelasId,
        }),
      );

  Future<ApiWaliKrs> waliKrs() async =>
      ApiWaliKrs.fromJson(await _client.getJson('/api/v1/dosen/wali/krs'));

  Future<void> putusKrs({
    required String npm,
    required String periodeId,
    required bool setujui,
    String? catatan,
  }) async {
    await _client.postJson('/api/v1/dosen/wali/krs', {
      'npm': npm,
      'periode_id': periodeId,
      'setujui': setujui,
      'catatan': catatan,
    });
  }

  Future<ApiWaliAsuhanList> waliAsuhan() async => ApiWaliAsuhanList.fromJson(
    await _client.getJson('/api/v1/dosen/wali/asuhan'),
  );

  Future<ApiBimbinganList> bimbingan({String? npm}) async {
    final q = npm == null || npm.isEmpty ? '' : '?npm=$npm';
    return ApiBimbinganList.fromJson(
      await _client.getJson('/api/v1/dosen/wali/bimbingan$q'),
    );
  }

  Future<ApiBimbingan> catatBimbingan({
    required String npm,
    required String topik,
    required String catatan,
    String? solusi,
    DateTime? tanggal,
  }) async {
    final raw = await _client.postJson('/api/v1/dosen/wali/bimbingan', {
      'npm': npm,
      'topik_bimbingan': topik,
      'catatan_dosen': catatan,
      'solusi_rekomendasi': solusi,
      if (tanggal != null) 'tanggal_konsultasi': _isoDate(tanggal),
    });
    return ApiBimbingan.fromJson(_map(raw));
  }

  Future<ApiPantauan> pantauan({String? periode}) async {
    final q = periode == null ? '' : '?periode=$periode';
    return ApiPantauan.fromJson(
      await _client.getJson('/api/v1/dosen/pantauan$q'),
    );
  }

  static String _isoDate(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}
