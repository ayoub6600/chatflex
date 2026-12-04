import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/auth/auth_screen.dart';
import 'package:chatflex_customer/src/features/auth/social_sign_in.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeSocialSignIn extends SocialSignIn {
  FakeSocialSignIn(this.options, {this.failure})
    : super(ChatFlexApiClient(baseUrl: 'https://example.test'));

  final SocialSignInOptions options;
  final SocialSignInFailure? failure;
  SocialCredential? exchanged;

  @override
  Future<SocialSignInOptions> load() async => options;

  @override
  Future<SocialCredential?> google(SocialSignInOptions options) async =>
      const SocialCredential(provider: 'google', idToken: 'g-token');

  @override
  Future<SocialCredential?> apple(SocialSignInOptions options) async =>
      const SocialCredential(provider: 'apple', idToken: 'a', nonce: 'n');

  @override
  Future<Map<String, dynamic>> exchange(SocialCredential credential) async {
    exchanged = credential;
    if (failure != null) throw failure!;
    return {
      'token': '1|abc',
      'user': {'id': 1, 'email': 'a@example.test'},
    };
  }
}

Future<void> openAuth(
  WidgetTester tester,
  SocialSignIn social, [
  List<Map<String, dynamic>?>? results,
]) async {
  tester.view.physicalSize = const Size(800, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () async {
            final result = await Navigator.of(context)
                .push<Map<String, dynamic>>(
                  MaterialPageRoute(
                    builder: (_) => AuthScreen(
                      api: ChatFlexApiClient(baseUrl: 'https://example.test'),
                      socialSignIn: social,
                    ),
                  ),
                );
            results?.add(result);
          },
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  test('server config only enables buttons this platform can use', () {
    final config = {
      'google': {'ios_client_id': 'ios-id', 'web_client_id': 'web-id'},
      'apple': {
        'ios_enabled': true,
        'web_service_id': 'com.chatflex.web',
        'web_redirect_uri': null,
      },
    };
    final ios = SocialSignInOptions.fromServer(config, web: false, ios: true);
    expect(ios.googleClientId, 'ios-id');
    expect(ios.apple, isTrue);
    final web = SocialSignInOptions.fromServer(config, web: true, ios: false);
    expect(web.googleClientId, 'web-id');
    expect(web.apple, isFalse, reason: 'web Apple needs a return URL');
    final android = SocialSignInOptions.fromServer(
      config,
      web: false,
      ios: false,
    );
    expect(android.any, isFalse);
  });

  testWidgets('buttons stay hidden until the server enables them', (
    tester,
  ) async {
    await openAuth(tester, FakeSocialSignIn(SocialSignInOptions.none));
    expect(find.text('المتابعة باستخدام Google'), findsNothing);
    expect(find.text('المتابعة باستخدام Apple'), findsNothing);
  });

  testWidgets('Continue with Google signs in and returns the session', (
    tester,
  ) async {
    final social = FakeSocialSignIn(
      const SocialSignInOptions(googleClientId: 'ios-id', appleNative: true),
    );
    final results = <Map<String, dynamic>?>[];
    await openAuth(tester, social, results);
    expect(find.text('المتابعة باستخدام Apple'), findsOneWidget);
    await tester.tap(find.text('المتابعة باستخدام Google'));
    await tester.pumpAndSettle();
    expect(social.exchanged?.idToken, 'g-token');
    expect(results.single?['token'], '1|abc');
  });

  testWidgets('explains when the provider did not share an email', (
    tester,
  ) async {
    await openAuth(
      tester,
      FakeSocialSignIn(
        const SocialSignInOptions(appleNative: true),
        failure: const SocialSignInFailure('email_required'),
      ),
    );
    await tester.tap(find.text('المتابعة باستخدام Apple'));
    await tester.pumpAndSettle();
    expect(find.text('لازم تسمح بمشاركة الإيميل باش نكملوا.'), findsOneWidget);
  });
}
