import 'package:dart_frog/dart_frog.dart';

import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:sia_web_server/http_helpers.dart';

String? _clean(dynamic value) {
  if (value == null) return null;
  final text = value.toString().trim();
  return text.isEmpty ? null : text;
}

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  final dosen = services(context).dosen;
  switch (context.request.method) {
    case HttpMethod.get:
      final npm = context.request.uri.queryParameters['npm'];
      final items = await dosen.bimbingan(actor, npm: npm);
      return ok({'items': items.map((e) => e.toJson()).toList()});
    case HttpMethod.post:
      final body = await jsonBody(context);
      final npm = _clean(body['npm']);
      if (npm == null) throw const ValidationException('npm wajib diisi.');
      final topik = _clean(body['topik_bimbingan']);
      if (topik == null) {
        throw const ValidationException('topik_bimbingan wajib diisi.');
      }
      final catatan = _clean(body['catatan_dosen']);
      if (catatan == null) {
        throw const ValidationException('catatan_dosen wajib diisi.');
      }
      DateTime? tanggal;
      final rawTanggal = _clean(body['tanggal_konsultasi']);
      if (rawTanggal != null) {
        tanggal = DateTime.tryParse(rawTanggal);
        if (tanggal == null) {
          throw const ValidationException(
            'Format tanggal_konsultasi tidak valid.',
          );
        }
      }
      final entry = await dosen.catatBimbingan(
        actor,
        CatatBimbinganInput(
          npm: npm,
          topikBimbingan: topik,
          catatanDosen: catatan,
          solusiRekomendasi: _clean(body['solusi_rekomendasi']),
          tanggalKonsultasi: tanggal,
        ),
      );
      return ok(entry.toJson());
    default:
      return Response.json(
        statusCode: 405,
        body: {'error': 'Method not allowed'},
      );
  }
}
