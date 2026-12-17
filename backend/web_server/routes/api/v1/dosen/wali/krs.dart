import 'package:dart_frog/dart_frog.dart';

import 'package:sia_backend_core/sia_backend_core.dart';
import 'package:sia_web_server/http_helpers.dart';

Future<Response> onRequest(RequestContext context) async {
  final actor = await requireUser(context);
  final dosen = services(context).dosen;
  switch (context.request.method) {
    case HttpMethod.get:
      final antrean = await dosen.waliAntrean(actor);
      return ok(antrean.toJson());
    case HttpMethod.post:
      final body = await jsonBody(context);
      final npm = body['npm']?.toString().trim() ?? '';
      final periodeId = body['periode_id']?.toString().trim() ?? '';
      if (npm.isEmpty) throw const ValidationException('npm wajib diisi.');
      if (periodeId.isEmpty) {
        throw const ValidationException('periode_id wajib diisi.');
      }
      final rawSetujui = body['setujui'];
      if (rawSetujui is! bool) {
        throw const ValidationException('setujui wajib bernilai boolean.');
      }
      await dosen.putusKrs(
        actor,
        npm,
        periodeId: periodeId,
        setujui: rawSetujui,
        catatan: body['catatan']?.toString(),
      );
      return ok({'ok': true});
    default:
      return Response.json(
        statusCode: 405,
        body: {'error': 'Method not allowed'},
      );
  }
}
