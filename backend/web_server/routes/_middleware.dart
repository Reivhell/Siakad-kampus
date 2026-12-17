import 'dart:io';

import 'package:dart_frog/dart_frog.dart';
import 'package:dotenv/dotenv.dart';
import 'package:sia_backend_core/sia_backend_core.dart';

import 'package:sia_web_server/app_services.dart';
import 'package:sia_web_server/http_helpers.dart';

final _env = DotEnv(includePlatformEnvironment: true)..load();
final _envValues = {
  for (final key in [
    'DATABASE_URL',
    'SUPABASE_URL',
    'SUPABASE_SERVICE_ROLE_KEY',
    'JWT_SECRET',
    'APP_ENV',
  ])
    if (_env.isDefined(key)) key: _env[key]!,
};
final _appEnv = _env['APP_ENV'] ?? 'development';
final _corsOrigin = _env['CORS_ORIGIN'] ?? '*';
final _corsHeaders = <String, String>{
  'Access-Control-Allow-Origin': _corsOrigin,
  'Access-Control-Allow-Methods': 'GET, POST, PUT, PATCH, DELETE, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type, Authorization',
  'Access-Control-Max-Age': '86400',
};

final _services = AppServices.fromEnvironment(env: _envValues);

Handler middleware(Handler handler) {
  return (context) async {
    if (context.request.method == HttpMethod.options) {
      return Response(statusCode: 204, headers: _corsHeaders);
    }

    Response response;
    try {
      response = await handler(context.provide(() => _services));
    } on AppException catch (e) {
      response = error(e);
    } on Exception catch (e, st) {
      if (_appEnv != 'production') {
        stderr.writeln('Unhandled: $e\n$st');
      }
      response = Response.json(
        statusCode: 500,
        body: {'error': 'Terjadi kesalahan pada server.'},
      );
    }

    return response.copyWith(headers: {...response.headers, ..._corsHeaders});
  };
}
