import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:siakad_kampus/admin/models/audit.dart';
import 'package:siakad_kampus/shared/api_client.dart';

/// Klien API palsu untuk QC widget tanpa server.
///
/// Payload mengikuti bentuk yang dibaca tiap halaman Admin, sehingga tes
/// menguji rendering nyata (bukan state error "Sesi API tidak tersedia").
ApiClient fakeApiClient() =>
    ApiClient(baseUrl: 'http://test', client: _FakeHttpClient());

class _FakeHttpClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = _payload(request.url.path);
    final bytes = utf8.encode(jsonEncode(body));
    return http.StreamedResponse(
      Stream.value(bytes),
      200,
      headers: {'content-type': 'application/json'},
    );
  }

  Object _payload(String path) {
    if (path.startsWith('/api/v1/dashboard')) {
      return {
        'mahasiswa_aktif': 1420,
        'dosen_aktif': 78,
        'program_studi': 4,
        'krs_aktif': 1338,
        'krs_menunggu': 12,
        'surat_menunggu': 3,
        'aktivitas_hari_ini': 45,
      };
    }
    if (path.startsWith('/api/v1/master')) {
      return {
        'program_studi': [
          {
            'id': 'p-ti',
            'kode': '10',
            'nama': 'Teknik Informatika',
            'jenjang': 'S1',
          },
          {
            'id': 'p-si',
            'kode': '20',
            'nama': 'Sistem Informasi',
            'jenjang': 'S1',
          },
        ],
        'periode_akademik': [
          {
            'id': 'per-2526-ganjil',
            'nama': 'Ganjil 2025/2026',
            'tahun_akademik': '2025/2026',
            'semester': 'GANJIL',
            'tanggal_mulai': '2025-09-01',
            'tanggal_selesai': '2026-01-24',
            'aktif': true,
          },
          {
            'id': 'per-2425-genap',
            'nama': 'Genap 2024/2025',
            'tahun_akademik': '2024/2025',
            'semester': 'GENAP',
            'tanggal_mulai': '2025-02-03',
            'tanggal_selesai': '2025-06-28',
            'aktif': false,
          },
        ],
        'ruangan': [
          {
            'id': 'r-lab1',
            'kode': 'LAB-KOMP-1',
            'nama': 'Lab Komputer 1',
            'kapasitas': 40,
            'gedung': 'Gedung Lab Terpadu',
          },
        ],
      };
    }
    if (path.startsWith('/api/v1/users')) {
      return {
        'items': [
          {
            'id': 'u-1',
            'nama_lengkap': 'Dr. Aris Munandar',
            'email': 'aris@kampus.ac.id',
            'roles': ['DOSEN'],
            'aktif': true,
          },
        ],
        'total': 1,
      };
    }
    if (path.startsWith('/api/v1/civitas/mahasiswa')) {
      return {
        'items': [
          {
            'npm': '2610010001',
            'nama_lengkap': 'Aditya Pratama',
            'id_program_studi': 'p-ti',
            'tahun_masuk': 2026,
            'status': 'AKTIF',
          },
        ],
        'total': 1,
      };
    }
    if (path.startsWith('/api/v1/civitas/dosen')) {
      return {
        'items': [
          {
            'nidn': '0412088501',
            'nama_lengkap': 'Dr. Aris Munandar',
            'id_program_studi': 'p-ti',
            'status': 'AKTIF',
          },
        ],
        'total': 1,
      };
    }
    if (path.startsWith('/api/v1/audit')) {
      final waktu = DateTime.utc(2026, 1, 1, 23, 30);
      final entry = AuditEntry(
        id: 'log-1',
        waktu: waktu,
        aktor: 'admin',
        aksi: 'UPDATE_NILAI',
        entitas: 'nilai',
        ip: '10.0.0.1',
        after: const {'field': 'nilai_akhir'},
      );
      return {
        'items': [
          {
            'id': entry.id,
            'dibuat_pada': waktu.toIso8601String(),
            'id_user': entry.aktor,
            'aksi': entry.aksi,
            'entitas': entry.entitas,
            'alamat_ip': entry.ip,
            'metadata': entry.after,
            'hash_sebelumnya': '',
            'hash_integritas': auditHash(entry, ''),
          },
        ],
        'total': 1,
      };
    }
    return <String, Object?>{};
  }
}
