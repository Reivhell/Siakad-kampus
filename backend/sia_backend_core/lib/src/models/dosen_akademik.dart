/// Model portal dosen untuk F3–F6: presensi, nilai, wali, bimbingan, pantauan.
library;

double? _d(Object? v) => v == null ? null : (v as num).toDouble();
String? _s(Object? v) => v?.toString();
String _iso(DateTime? d) => d?.toIso8601String() ?? '';
DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse(v.toString());

// ------------------------------------------------------------------ presensi

class RekapPresensiItem {
  const RekapPresensiItem({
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

  Map<String, Object?> toJson() => {
    'krs_id': krsId,
    'npm': npm,
    'nama_lengkap': namaLengkap,
    'status': status,
    'keterangan': keterangan,
  };
}

class PertemuanPresensi {
  const PertemuanPresensi({
    required this.id,
    required this.kelasId,
    required this.pertemuanKe,
    required this.tanggalPertemuan,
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
  final DateTime tanggalPertemuan;
  final String? topik;
  final String metode;
  final String? idDosenPengajar;
  final String? jamMulai;
  final String? jamSelesai;
  final List<RekapPresensiItem> rekap;

  bool get sudahTercatat => rekap.isNotEmpty;

  Map<String, Object?> toJson() => {
    'id': id,
    'kelas_id': kelasId,
    'pertemuan_ke': pertemuanKe,
    'tanggal_pertemuan': _iso(tanggalPertemuan),
    'topik': topik,
    'metode': metode,
    'id_dosen_pengajar': idDosenPengajar,
    'jam_mulai': jamMulai,
    'jam_selesai': jamSelesai,
    'rekap': rekap.map((r) => r.toJson()).toList(),
  };
}

class PresensiKelas {
  const PresensiKelas({required this.kelasId, required this.items});
  final String kelasId;
  final List<PertemuanPresensi> items;

  Map<String, Object?> toJson() => {
    'kelas_id': kelasId,
    'items': items.map((e) => e.toJson()).toList(),
  };
}

class CreatePertemuanInput {
  const CreatePertemuanInput({
    required this.tanggalPertemuan,
    this.topik,
    this.metode = 'LURING',
    this.jamMulai,
    this.jamSelesai,
    this.idDosenPengajar,
  });

  final DateTime tanggalPertemuan;
  final String? topik;
  final String metode;
  final String? jamMulai;
  final String? jamSelesai;
  final String? idDosenPengajar;
}

class RekapInputItem {
  const RekapInputItem({
    required this.krsId,
    required this.status,
    this.keterangan,
  });
  final String krsId;
  final String status;
  final String? keterangan;
}

// --------------------------------------------------------------------- nilai

class NilaiPeserta {
  const NilaiPeserta({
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

  Map<String, Object?> toJson() => {
    'krs_id': krsId,
    'npm': npm,
    'nama_lengkap': namaLengkap,
    'nilai_tugas': nilaiTugas,
    'nilai_uts': nilaiUts,
    'nilai_uas': nilaiUas,
    'nilai_akhir': nilaiAkhir,
    'huruf_nilai': hurufNilai,
    'bobot_nilai': bobotNilai,
    'sudah_final': sudahFinal,
  };
}

class NilaiKelas {
  const NilaiKelas({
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

  /// `FINAL`, `DRAFT`, atau `KOSONG`.
  final String status;
  final Map<String, double> bobot;
  final List<NilaiPeserta> peserta;
  final String? periodeId;

  int get jumlahTerisi =>
      peserta.where((p) => p.lengkap || p.nilaiAkhir != null).length;

  bool get semuaLengkap =>
      peserta.isNotEmpty && peserta.every((p) => p.lengkap);

  Map<String, int> get distribusi {
    final out = <String, int>{for (final h in ['A', 'AB', 'B', 'BC', 'C', 'D', 'E']) h: 0};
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
        .toList(growable: false);
    if (nilai.isEmpty) return null;
    final sum = nilai.fold(0.0, (a, b) => a + b);
    return double.parse((sum / nilai.length).toStringAsFixed(2));
  }

  Map<String, Object?> toJson() => {
    'kelas_id': kelasId,
    'kode_kelas': kodeKelas,
    'nama_mk': namaMk,
    'sks': sks,
    'pengampu_utama': pengampuUtama,
    'status': status,
    'periode_id': periodeId,
    'bobot': bobot,
    'peserta': peserta.map((p) => p.toJson()).toList(),
    'distribusi': distribusi,
    'rata_rata': rataRata,
  };
}

class NilaiRowUpdate {
  const NilaiRowUpdate({
    required this.krsId,
    this.nilaiTugas,
    this.nilaiUts,
    this.nilaiUas,
    this.nilaiAkhir,
    this.hurufNilai,
    this.bobotNilai,
  });

  final String krsId;
  final double? nilaiTugas;
  final double? nilaiUts;
  final double? nilaiUas;
  final double? nilaiAkhir;
  final String? hurufNilai;
  final double? bobotNilai;
}

class NilaiKomponenInput {
  const NilaiKomponenInput({
    required this.krsId,
    this.nilaiTugas,
    this.nilaiUts,
    this.nilaiUas,
  });
  final String krsId;
  final double? nilaiTugas;
  final double? nilaiUts;
  final double? nilaiUas;
}

class SimpanNilaiInput {
  const SimpanNilaiInput({required this.kelasId, required this.items});
  final String kelasId;
  final List<NilaiKomponenInput> items;
}

// ---------------------------------------------------------------------- wali

class WaliJadwalSlot {
  const WaliJadwalSlot({
    required this.hari,
    required this.jamMulai,
    required this.jamSelesai,
  });
  final int hari;
  final String jamMulai;
  final String jamSelesai;
}

class WaliKrsRow {
  const WaliKrsRow({
    required this.krsId,
    required this.kelasId,
    required this.kodeKelas,
    required this.namaMk,
    required this.sks,
    required this.status,
    this.jadwal = const [],
  });

  final String krsId;
  final String kelasId;
  final String kodeKelas;
  final String namaMk;
  final int sks;
  final String status;
  final List<WaliJadwalSlot> jadwal;

  Map<String, Object?> toJson() => {
    'krs_id': krsId,
    'kelas_id': kelasId,
    'kode_kelas': kodeKelas,
    'nama_mk': namaMk,
    'sks': sks,
    'status': status,
    'jadwal_hari': jadwal.map((j) => j.hari).toList(),
  };
}

/// Data mentah rencana KRS dari repository (belum divalidasi).
class WaliKrsPlan {
  const WaliKrsPlan({
    required this.npm,
    required this.namaLengkap,
    required this.periodeId,
    this.prodi = '-',
    this.periodeNama,
    this.semester = 1,
    this.ipsLalu,
    this.nilaiLalu = const {},
    required this.rows,
  });

  final String npm;
  final String namaLengkap;
  final String prodi;
  final String periodeId;
  final String? periodeNama;
  final int semester;
  final double? ipsLalu;

  /// SKS per mata kuliah yang sudah ditempuh (untuk totalSks kumulatif di
  /// asuhan/pantauan). Kunci = kode mata kuliah.
  final Map<String, int> nilaiLalu;
  final List<WaliKrsRow> rows;
}

/// Rencana KRS yang sudah divalidasi aturan SKS & bentrok jadwal.
class WaliKrsItem {
  const WaliKrsItem({
    required this.npm,
    required this.namaLengkap,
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
  final String namaLengkap;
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
  final List<WaliKrsRow> rows;

  Map<String, Object?> toJson() => {
    'npm': npm,
    'nama_lengkap': namaLengkap,
    'prodi': prodi,
    'periode_id': periodeId,
    'periode': periodeNama,
    'semester': semester,
    'ips_lalu': ipsLalu,
    'total_sks': totalSks,
    'plafon_sks': plafonSks,
    'bentrok': bentrok,
    'alasan': alasan,
    'can_approve': canApprove,
    'items': rows.map((r) => r.toJson()).toList(),
  };
}

class WaliKrsAntrean {
  const WaliKrsAntrean({required this.items});
  final List<WaliKrsItem> items;

  Map<String, Object?> toJson() => {
    'items': items.map((e) => e.toJson()).toList(),
  };
}

class WaliAsuhan {
  const WaliAsuhan({
    required this.npm,
    required this.nama,
    required this.prodi,
    required this.semester,
    required this.totalSks,
    this.ipsHistory = const [],
    this.spLevel,
    this.hasProposal = false,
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
  final bool hasProposal;
  final String status;
  final DateTime? bimbinganTerakhir;

  double? get ipsTerakhir =>
      ipsHistory.isEmpty ? null : ipsHistory.last;

  WaliAsuhan withSpLevel(String? level) => WaliAsuhan(
    npm: npm,
    nama: nama,
    prodi: prodi,
    semester: semester,
    totalSks: totalSks,
    ipsHistory: ipsHistory,
    spLevel: level,
    hasProposal: hasProposal,
    status: status,
    bimbinganTerakhir: bimbinganTerakhir,
  );

  Map<String, Object?> toJson() => {
    'npm': npm,
    'nama_lengkap': nama,
    'prodi': prodi,
    'semester': semester,
    'total_sks': totalSks,
    'ips_history': ipsHistory,
    'ips_terakhir': ipsTerakhir,
    'sp_level': spLevel,
    'has_proposal': hasProposal,
    'status': status,
    'bimbingan_terakhir': bimbinganTerakhir?.toIso8601String(),
  };
}

class BimbinganEntry {
  const BimbinganEntry({
    required this.id,
    required this.npm,
    required this.namaMahasiswa,
    required this.idDosen,
    required this.idPeriodeAkademik,
    required this.tanggalKonsultasi,
    required this.topikBimbingan,
    required this.catatanDosen,
    this.solusiRekomendasi,
    this.statusVerifikasiKrs = false,
    this.dibuatPada,
  });

  final String id;
  final String npm;
  final String namaMahasiswa;
  final String idDosen;
  final String idPeriodeAkademik;
  final DateTime tanggalKonsultasi;
  final String topikBimbingan;
  final String catatanDosen;
  final String? solusiRekomendasi;
  final bool statusVerifikasiKrs;
  final DateTime? dibuatPada;

  Map<String, Object?> toJson() => {
    'id': id,
    'npm': npm,
    'nama_mahasiswa': namaMahasiswa,
    'id_dosen': idDosen,
    'id_periode_akademik': idPeriodeAkademik,
    'tanggal_konsultasi': _iso(tanggalKonsultasi),
    'topik_bimbingan': topikBimbingan,
    'catatan_dosen': catatanDosen,
    'solusi_rekomendasi': solusiRekomendasi,
    'status_verifikasi_krs': statusVerifikasiKrs,
    'dibuat_pada': _iso(dibuatPada),
  };
}

class CatatBimbinganInput {
  const CatatBimbinganInput({
    required this.npm,
    required this.topikBimbingan,
    required this.catatanDosen,
    this.solusiRekomendasi,
    this.tanggalKonsultasi,
  });
  final String npm;
  final String topikBimbingan;
  final String catatanDosen;
  final String? solusiRekomendasi;
  final DateTime? tanggalKonsultasi;
}

// ------------------------------------------------------------------ pantauan

class PantauanKehadiranRow {
  const PantauanKehadiranRow({
    required this.kelasId,
    required this.kodeKelas,
    required this.npm,
    required this.nama,
    required this.hadir,
    required this.izin,
    required this.sakit,
    required this.alpha,
    required this.dispensasi,
    required this.total,
  });
  final String kelasId;
  final String kodeKelas;
  final String npm;
  final String nama;
  final int hadir;
  final int izin;
  final int sakit;
  final int alpha;
  final int dispensasi;
  final int total;
}

class PantauanNilaiRow {
  const PantauanNilaiRow({
    required this.kelasId,
    required this.kodeKelas,
    required this.namaMk,
    required this.npm,
    required this.nama,
    required this.huruf,
    required this.sudahFinal,
  });
  final String kelasId;
  final String kodeKelas;
  final String namaMk;
  final String npm;
  final String nama;
  final String? huruf;
  final bool sudahFinal;
}

class PantauanRaw {
  const PantauanRaw({
    this.kehadiran = const [],
    this.nilai = const [],
    this.asuhan = const [],
  });
  final List<PantauanKehadiranRow> kehadiran;
  final List<PantauanNilaiRow> nilai;
  final List<WaliAsuhan> asuhan;
}

class PerhatianItem {
  const PerhatianItem({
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
  final String jenis; // kehadiran | ips | sp
  final String? kelasId;
  final int tingkat;

  Map<String, Object?> toJson() => {
    'npm': npm,
    'nama': nama,
    'konteks': konteks,
    'sinyal': sinyal,
    'jenis': jenis,
    'kelas_id': kelasId,
    'tingkat': tingkat,
  };
}

class DistribusiKelas {
  const DistribusiKelas({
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

  Map<String, Object?> toJson() => {
    'kelas_id': kelasId,
    'kode_kelas': kodeKelas,
    'nama_mk': namaMk,
    'sementara': sementara,
    'distribusi': distribusi,
    'terisi': terisi,
  };
}

class PantauanDosen {
  const PantauanDosen({
    required this.perhatian,
    required this.distribusi,
    required this.asuhan,
  });
  final List<PerhatianItem> perhatian;
  final List<DistribusiKelas> distribusi;
  final List<WaliAsuhan> asuhan;

  Map<String, Object?> toJson() => {
    'perhatian': perhatian.map((e) => e.toJson()).toList(),
    'distribusi': distribusi.map((e) => e.toJson()).toList(),
    'asuhan': asuhan.map((e) => e.toJson()).toList(),
  };
}

// ---------------------------------------------------------- parsing helper

Map<String, dynamic> asMap(Object? v) =>
    (v as Map).map((k, v) => MapEntry(k.toString(), v));

double? asDouble(Object? v) => _d(v);
String? asString(Object? v) => _s(v);
DateTime? asDate(Object? v) => _date(v);
