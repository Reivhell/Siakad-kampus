import 'package:dart_frog/dart_frog.dart';
import 'package:sia_backend_core/sia_backend_core.dart';

import 'package:sia_web_server/http_helpers.dart';

final _uuid = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
  caseSensitive: false,
);

Future<Response> onRequest(RequestContext context, String token) async {
  if (context.request.method != HttpMethod.get) {
    return Response.json(
      statusCode: 405,
      body: {'error': 'Method not allowed'},
    );
  }
  final value = token.trim();
  if (!_uuid.hasMatch(value)) {
    throw const ValidationException('Token verifikasi tidak valid.');
  }
  final letter = await services(context).letters.verifyLetter(value);
  if (letter == null) {
    return Response.json(
      statusCode: 404,
      body: {'error': 'Dokumen tidak ditemukan atau belum terbit.'},
    );
  }
  return ok(letter);
}
