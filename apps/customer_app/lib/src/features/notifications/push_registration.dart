import 'package:api_client/api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Push notifications on iPhone (Apple's service directly, no Firebase).
/// Everything fails quietly: notifications are a bonus, never a blocker.
class PushRegistration {
  PushRegistration({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel('chatflex/push'),
      _supported =
          supported ?? (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS);

  final MethodChannel _channel;
  final bool _supported;
  String? _token;

  /// Asks permission once (iOS remembers the answer) and saves this phone
  /// for the signed-in customer.
  Future<void> register(ChatFlexApiClient api, {required String locale}) async {
    if (!_supported) return;
    try {
      final token = await _channel.invokeMethod<String>('register');
      if (token == null || token.isEmpty) return;
      await api.registerPushDevice(
        token,
        environment: kReleaseMode ? 'production' : 'sandbox',
        locale: locale == 'en' ? 'en' : 'ar',
      );
      _token = token;
    } catch (_) {}
  }

  /// On sign-out, so the next person on this phone doesn't get them.
  Future<void> forget(ChatFlexApiClient api) async {
    final token = _token;
    _token = null;
    if (token == null) return;
    try {
      await api.forgetPushDevice(token);
    } catch (_) {}
  }

  /// Runs [onTap] with the notification's data when the customer taps one,
  /// including the tap that opened the app.
  Future<void> listen(void Function(Map<String, dynamic> data) onTap) async {
    if (!_supported) return;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tapped' && call.arguments is Map) {
        onTap(Map<String, dynamic>.from(call.arguments as Map));
      }
    });
    try {
      final first = await _channel.invokeMethod<Map<Object?, Object?>>(
        'takeTapped',
      );
      if (first != null) onTap(Map<String, dynamic>.from(first));
    } catch (_) {}
  }
}
