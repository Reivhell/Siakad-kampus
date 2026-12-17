import 'package:dart_frog/dart_frog.dart';
import 'package:sia_backend_core/sia_backend_core.dart';

import 'package:sia_web_server/http_helpers.dart';

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  if (context.request.method != HttpMethod.post) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }
  final body = await jsonBody(context);
  final item = await services(context).master.savePeriode(
    actor,
    id: body['id'] as String?,
    nama: (body['nama'] ?? '').toString(),
    tahunAkademik: (body['tahun_akademik'] ?? body['tahun'] ?? '').toString(),
    semester: (body['semester'] ?? '').toString(),
    tanggalMulai: _date(
      body['tanggal_mulai'] ?? body['mulai'],
      'tanggal_mulai',
    ),
    tanggalSelesai: _date(
      body['tanggal_selesai'] ?? body['selesai'],
      'tanggal_selesai',
    ),
    aktif: body['aktif'] == true,
  );
  return ok(item.toJson(), status: body['id'] == null ? 201 : 200);
}

DateTime _date(Object? value, String field) {
  final parsed = DateTime.tryParse((value ?? '').toString());
  if (parsed == null) {
    throw ValidationException(
      '$field wajib berupa tanggal valid (YYYY-MM-DD).',
    );
  }
  return parsed;
}
