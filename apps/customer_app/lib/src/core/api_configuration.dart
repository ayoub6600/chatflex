import 'package:flutter/foundation.dart';

abstract final class ApiConfiguration {
  /// Release builds must receive an explicit HTTPS API URL for device login.
  /// In development the local Laravel server is available on the host machine.
  static const baseUrl = String.fromEnvironment(
    'CHATFLEX_API_URL',
    defaultValue: kReleaseMode ? '' : 'http://127.0.0.1:8000',
  );
}
