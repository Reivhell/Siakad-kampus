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
  final kelasId = body['kelas_id']?.toString().trim() ?? '';
  if (kelasId.isEmpty) {
    throw const ValidationException('kelas_id wajib diisi.');
  }
  final data = await services(context).dosen.finalisasiNilai(actor, kelasId);
  return ok(data.toJson());
}
