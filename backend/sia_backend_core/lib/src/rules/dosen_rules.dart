/// Aturan domain portal dosen — salinan sengaja tanpa Flutter agar backend
/// dapat memakai ambang yang sama dengan `lib/admin/rules/admin_thresholds.dart`.
library;

abstract final class DosenThresholds {
  // Penilaian
  static const scoreMin = 0.0;
  static const scoreMax = 100.0;
  static const bobotLulusMin = 2.0;

  // Presensi
  static const uasMinPct = 75.0;
  static const meetingsTarget = 16;

  // Plafon SKS berdasarkan IPS lampau
  static const sksMabaPaket = 20;
  static const plafonCumlaude = 24;
  static const plafonBaik = 21;
  static const plafonCukup = 18;
  static const plafonKurang = 15;
  static const plafonMin = 12;
  static const ipsCumlaude = 3.0;
  static const ipsBaik = 2.5;
  static const ipsCukup = 2.0;
  static const ipsKurang = 1.5;

  // Peringatan studi / SP
  static const ipkLulusMin = 2.0;
  static const spTengahSemester = 6;
  static const spTengahSks = 80;
  static const masaStudiWarn = 12;

  // Beban asuhan
  static const asuhanOverload = 45;

  // IPS berisiko (pantauan)
  static const atRiskIps = 2.0;

  /// Bobot default komponen nilai bila kelas belum punya bobot khusus.
  static const defaultWeights = <String, double>{
    'tugas': 20,
    'uts': 30,
    'uas': 50,
  };

  static const gradeBobot = <String, double>{
    'A': 4.0,
    'AB': 3.5,
    'B': 3.0,
    'BC': 2.5,
    'C': 2.0,
    'D': 1.0,
    'E': 0.0,
  };
}

class GradeResult {
  const GradeResult(this.huruf, this.bobot, this.predikat);
  final String huruf;
  final double bobot;
  final String predikat;
}

/// Konversi 7-tier (sama dengan `lib/admin/models/grading.dart`).
GradeResult convertScore(num score) {
  final s = score.toDouble();
  if (s < DosenThresholds.scoreMin || s > DosenThresholds.scoreMax) {
    throw ArgumentError('Skor 0-100.');
  }
  if (s >= 85) return const GradeResult('A', 4.0, 'Sangat Baik');
  if (s >= 80) return const GradeResult('AB', 3.5, 'Antara Sangat Baik dan Baik');
  if (s >= 75) return const GradeResult('B', 3.0, 'Baik');
  if (s >= 70) return const GradeResult('BC', 2.5, 'Cukup Baik');
  if (s >= 65) return const GradeResult('C', 2.0, 'Cukup');
  if (s >= 50) return const GradeResult('D', 1.0, 'Kurang');
  return const GradeResult('E', 0.0, 'Tidak Lulus');
}

double bobotOf(String huruf) => DosenThresholds.gradeBobot[huruf] ?? 0.0;

bool isPassingGrade(String huruf) =>
    bobotOf(huruf) >= DosenThresholds.bobotLulusMin;

/// NA tertimbang; total bobot wajib 100%.
double weightedFinal(
  Map<String, double> weights,
  Map<String, double> scores,
) {
  final total = weights.values.fold(0.0, (a, b) => a + b);
  if ((total - 100).abs() > 0.001) {
    throw ArgumentError('Total bobot harus 100% (dapat $total).');
  }
  var na = 0.0;
  weights.forEach((k, w) {
    final s = scores[k] ?? 0;
    if (s < DosenThresholds.scoreMin || s > DosenThresholds.scoreMax) {
      throw ArgumentError('Skor $k 0-100.');
    }
    na += w / 100 * s;
  });
  return double.parse(na.toStringAsFixed(2));
}

/// Plafon SKS dari IPS lampau; maba (smt <= 2 / IPS null) memakai paket 20.
int hitungPlafonSks({required int semester, double? ips}) {
  if (semester <= 2 || ips == null) return DosenThresholds.sksMabaPaket;
  if (ips >= DosenThresholds.ipsCumlaude) return DosenThresholds.plafonCumlaude;
  if (ips >= DosenThresholds.ipsBaik) return DosenThresholds.plafonBaik;
  if (ips >= DosenThresholds.ipsCukup) return DosenThresholds.plafonCukup;
  if (ips >= DosenThresholds.ipsKurang) return DosenThresholds.plafonKurang;
  return DosenThresholds.plafonMin;
}

/// SP-1/2/3 sama dengan `lib/admin/models/advising.dart`.
String? spLevel({
  required List<double> ipsHistory,
  required int semester,
  required int totalSks,
  required bool hasProposal,
}) {
  if (semester >= DosenThresholds.masaStudiWarn && !hasProposal) {
    return 'SP-3';
  }
  if (ipsHistory.length >= 2 &&
      ipsHistory[ipsHistory.length - 1] < DosenThresholds.ipkLulusMin &&
      ipsHistory[ipsHistory.length - 2] < DosenThresholds.ipkLulusMin) {
    return 'SP-2';
  }
  if (semester == DosenThresholds.spTengahSemester &&
      totalSks < DosenThresholds.spTengahSks) {
    return 'SP-2';
  }
  if (ipsHistory.isNotEmpty &&
      ipsHistory.last < DosenThresholds.ipkLulusMin) {
    return 'SP-1';
  }
  return null;
}

bool overloadAsuhan(int total) => total > DosenThresholds.asuhanOverload;

class AttendanceEligibility {
  const AttendanceEligibility(this.eligible, this.percentage, this.reason);
  final bool eligible;
  final double percentage;
  final String reason;
}

/// Evaluator kehadiran UAS (sama dengan `evaluateUas` di admin).
AttendanceEligibility evaluateUas({
  required int total,
  required int hadir,
  required int dispensasi,
}) {
  if (total == 0) {
    return const AttendanceEligibility(
      true,
      100,
      'Belum ada sesi - dianggap memenuhi.',
    );
  }
  final raw = (hadir + dispensasi) / total * 100;
  final pct = double.parse(raw.toStringAsFixed(2));
  return AttendanceEligibility(
    pct >= DosenThresholds.uasMinPct,
    pct,
    pct >= DosenThresholds.uasMinPct
        ? 'Kehadiran memenuhi ambang.'
        : 'Kehadiran di bawah ${DosenThresholds.uasMinPct.toStringAsFixed(0)}%.',
  );
}

/// Slot jadwal ringkas untuk deteksi bentrok rencana KRS.
class JadwalInterval {
  const JadwalInterval({
    required this.hari,
    required this.mulaiMenit,
    required this.selesaiMenit,
  });
  final int hari;
  final int mulaiMenit;
  final int selesaiMenit;
}

int _menit(String hhmm) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})').firstMatch(hhmm.trim());
  if (m == null) return 0;
  return int.parse(m.group(1)!) * 60 + int.parse(m.group(2)!);
}

bool intervalOverlap(int aStart, int aEnd, int bStart, int bEnd) =>
    aStart < bEnd && aEnd > bStart;

/// Bentrok jadwal antar kelas dalam satu rencana KRS.
/// [kelasJadwal]: kelasId -> daftar slot (hari, jam 'HH:MM').
List<String> cekBentrokRencana({
  required Map<String, String> kodeKelas,
  required Map<String, List<(String, String, String)>> kelasJadwal,
}) {
  final ids = kodeKelas.keys.toList();
  final bentrok = <String>[];
  String hariLabel(int h) => switch (h) {
    1 => 'Senin',
    2 => 'Selasa',
    3 => 'Rabu',
    4 => 'Kamis',
    5 => 'Jumat',
    6 => 'Sabtu',
    7 => 'Minggu',
    _ => 'Hari $h',
  };
  for (var i = 0; i < ids.length; i++) {
    for (var j = i + 1; j < ids.length; j++) {
      final a = ids[i];
      final b = ids[j];
      final slotsA = kelasJadwal[a] ?? const [];
      final slotsB = kelasJadwal[b] ?? const [];
      for (final sa in slotsA) {
        final ha = int.tryParse(sa.$1) ?? 0;
        for (final sb in slotsB) {
          final hb = int.tryParse(sb.$1) ?? 0;
          if (ha != hb || ha == 0) continue;
          if (intervalOverlap(
            _menit(sa.$2),
            _menit(sa.$3),
            _menit(sb.$2),
            _menit(sb.$3),
          )) {
            final label =
                '${kodeKelas[a]} × ${kodeKelas[b]} (${hariLabel(ha)} '
                '${sa.$2}–${sa.$3})';
            if (!bentrok.contains(label)) bentrok.add(label);
          }
        }
      }
    }
  }
  return bentrok;
}

String? validasiJam(String? value, String field) {
  final v = value?.trim();
  if (v == null || v.isEmpty) return null;
  if (!RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(v)) {
    return 'Format $field harus HH:MM.';
  }
  return null;
}
