import 'dart:io';

import 'package:dart_frog/dart_frog.dart';

import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:sia_web_server/http_helpers.dart';

String _requiredString(Map<String, Object?> body, String key) {
  final value = body[key];
  if (value == null || value.toString().trim().isEmpty) {
    throw ValidationException('$key wajib diisi.');
  }
  return value.toString().trim();
}

String? _optionalString(Map<String, Object?> body, String key) {
  final value = body[key];
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

DateTime? _optionalDate(Map<String, Object?> body, String key) {
  final text = _optionalString(body, key);
  if (text == null) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) throw ValidationException('Format $key tidak valid.');
  return parsed;
}

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  final dosen = services(context).dosen;
  switch (context.request.method) {
    case HttpMethod.get:
      final kelasId = context.request.uri.queryParameters['kelas_id'];
      final data = await dosen.presensiKelas(actor, kelasId ?? '');
      return ok(data.toJson());
    case HttpMethod.post:
      final body = await jsonBody(context);
      final kelasId = _requiredString(body, 'kelas_id');
      final tanggal = _optionalDate(body, 'tanggal_pertemuan');
      if (tanggal == null) {
        throw const ValidationException('tanggal_pertemuan wajib diisi.');
      }
      final data = await dosen.buatPertemuan(
        actor,
        kelasId,
        CreatePertemuanInput(
          tanggalPertemuan: tanggal,
          topik: _optionalString(body, 'topik'),
          metode: _optionalString(body, 'metode') ?? 'LURING',
          jamMulai: _optionalString(body, 'jam_mulai'),
          jamSelesai: _optionalString(body, 'jam_selesai'),
          idDosenPengajar: _optionalString(body, 'id_dosen_pengajar'),
        ),
      );
      return ok(data.toJson(), status: HttpStatus.created);
    default:
      return Response.json(
        statusCode: 405,
        body: {'error': 'Method not allowed'},
      );
  }
}
