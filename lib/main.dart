import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/theme/siakad_theme.dart';
import 'shared/api_client.dart';
import 'shared/auth_service.dart';
import 'shared/login/role_gate.dart';
import 'shared/widgets/siakad_adaptive.dart';

/// Alamat backend. Bisa dioverride saat build:
/// `flutter run --dart-define=API_BASE_URL=http://192.168.1.10:8080`.
const _configuredBaseUrl = String.fromEnvironment('API_BASE_URL');

String _defaultBaseUrl() {
  if (_configuredBaseUrl.isNotEmpty) return _configuredBaseUrl;
  // Emulator Android: 127.0.0.1 menunjuk ke emulator, host ada di 10.0.2.2.
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    return 'http://10.0.2.2:8080';
  }
  return 'http://127.0.0.1:8080';
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final apiClient = ApiClient(baseUrl: _defaultBaseUrl());
  final auth = AuthService(apiClient: apiClient);
  await auth.init();
  runApp(
    ProviderScope(
      child: SiakadApp(apiClient: apiClient, auth: auth),
    ),
  );
}

class SiakadApp extends StatelessWidget {
  final ApiClient apiClient;
  final AuthService auth;

  const SiakadApp({super.key, required this.apiClient, required this.auth});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SIAKAD KAMPUS',
      theme: SiakadTheme.light,
      darkTheme: SiakadTheme.dark,
      home: RoleGate(apiClient: apiClient, auth: auth),
      debugShowCheckedModeBanner: false,
      builder: (context, child) =>
          SiakadAdaptive.wrap(context, child ?? const SizedBox.shrink()),
    );
  }
}
