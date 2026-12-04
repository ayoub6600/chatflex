import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/notifications/push_registration.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _PushApi extends ChatFlexApiClient {
  _PushApi() : super(baseUrl: 'https://example.test');

  final saved = <String>[];
  final forgotten = <String>[];
  String? locale;

  @override
  Future<void> registerPushDevice(
    String token, {
    required String environment,
    required String locale,
  }) async {
    saved.add(token);
    this.locale = locale;
  }

  @override
  Future<void> forgetPushDevice(String token) async => forgotten.add(token);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('chatflex/push');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test(
    'saves the phone, opens a tapped chat and forgets on sign-out',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'register':
            return 'ab' * 32;
          case 'takeTapped':
            return {'conversation_id': 7};
        }
        return null;
      });
      final api = _PushApi();
      final push = PushRegistration(channel: channel, supported: true);
      final taps = <Map<String, dynamic>>[];

      await push.listen(taps.add);
      await push.register(api, locale: 'ar-LY');
      await push.forget(api);
      await push.forget(api);

      expect(taps.single['conversation_id'], 7);
      expect(api.saved, ['ab' * 32]);
      expect(api.locale, 'ar');
      expect(api.forgotten, ['ab' * 32]);
    },
  );

  test('does nothing where notifications are not supported', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls++;
      return 'token';
    });
    final api = _PushApi();
    final push = PushRegistration(channel: channel, supported: false);

    await push.register(api, locale: 'en');
    await push.listen((_) {});

    expect(calls, 0);
    expect(api.saved, isEmpty);
  });

  test('a refused permission fails quietly', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'denied'),
    );
    final api = _PushApi();
    await PushRegistration(
      channel: channel,
      supported: true,
    ).register(api, locale: 'en');
    expect(api.saved, isEmpty);
  });
}
