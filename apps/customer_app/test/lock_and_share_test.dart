import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/security/app_lock.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'message_bubble_test.dart' show RatingApi;

Widget _app(Widget home, {AppLockSettings? lock}) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  builder: (context, child) => lock == null
      ? child!
      : AppLockScope(
          settings: lock,
          child: AppLockGate(settings: lock, child: child!),
        ),
  home: home,
);

void main() {
  testWidgets('the lock asks for Face ID before showing the app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'chatflex_app_lock': true});
    var answer = false;
    var asked = 0;
    final lock = AppLockSettings(
      authenticate: (_) async {
        asked++;
        return answer;
      },
      supported: () async => true,
      signedIn: () async => true,
    );
    await lock.load();
    await tester.pumpWidget(
      _app(const Scaffold(body: Text('المحادثات')), lock: lock),
    );
    expect(find.byKey(const ValueKey('app-lock')), findsOneWidget);
    expect(find.text('المحادثات'), findsNothing);

    await tester.tap(find.byKey(const ValueKey('app-unlock')));
    await tester.pump();
    expect(find.byKey(const ValueKey('app-lock')), findsOneWidget);

    answer = true;
    await tester.tap(find.byKey(const ValueKey('app-unlock')));
    await tester.pump();
    expect(asked, 2);
    expect(find.text('المحادثات'), findsOneWidget);
    expect(find.byKey(const ValueKey('app-lock')), findsNothing);
  });

  testWidgets(
    'cancelling Face ID is never a dead end: sign out opens the app',
    (tester) async {
      SharedPreferences.setMockInitialValues({'chatflex_app_lock': true});
      FlutterSecureStorage.setMockInitialValues({'chatflex_session': 't'});
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      final lock = AppLockSettings(
        authenticate: (_) async => false,
        supported: () async => true,
        signedIn: () async => true,
      );
      await lock.load();
      await tester.pumpWidget(
        _app(const Scaffold(body: Text('المحادثات')), lock: lock),
      );
      await tester.tap(find.byKey(const ValueKey('app-unlock')));
      await tester.pump();
      expect(find.byKey(const ValueKey('app-lock')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('app-lock-sign-out')));
      await tester.pumpAndSettle();
      expect(find.text('المحادثات'), findsOneWidget);
      expect(lock.enabled, isFalse);
      expect(lock.signOuts, 1);
      expect(
        await const FlutterSecureStorage().read(key: 'chatflex_session'),
        isNull,
      );
    },
  );

  test('without an account the old lock setting is ignored', () async {
    SharedPreferences.setMockInitialValues({'chatflex_app_lock': true});
    final lock = AppLockSettings(
      authenticate: (_) async => false,
      supported: () async => true,
      signedIn: () async => false,
    );
    await lock.load();
    expect(lock.locked, isFalse);
    expect(lock.enabled, isFalse);
  });

  test('turning the lock on needs Face ID first', () async {
    SharedPreferences.setMockInitialValues({});
    var answer = false;
    final lock = AppLockSettings(
      authenticate: (_) async => answer,
      supported: () async => true,
    );
    await lock.load();
    expect(await lock.setEnabled(true, 'x'), isFalse);
    expect(lock.enabled, isFalse);
    answer = true;
    expect(await lock.setEnabled(true, 'x'), isTrue);
    expect(lock.enabled, isTrue);
    expect(lock.locked, isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('chatflex_app_lock'), isTrue);
  });

  testWidgets('a reply is shared as text or as a picture', (tester) async {
    // Signed in, the chat watches the network for offline mode.
    final messenger = tester.binding.defaultBinaryMessenger;
    for (final name in const [
      'dev.fluttercommunity.plus/connectivity_status',
      'dev.fluttercommunity.plus/connectivity',
    ]) {
      messenger.setMockMethodCallHandler(
        MethodChannel(name),
        (call) async => call.method == 'check' ? <String>['wifi'] : null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(MethodChannel(name), null),
      );
    }
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shared = <String>[];
    final pictures = <XFile>[];
    await tester.pumpWidget(
      _app(
        ChatScreen(
          api: RatingApi(),
          share: ({text, files, origin}) async {
            if (text != null) shared.add(text);
            pictures.addAll(files ?? const []);
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('composer')), 'أهلاً');
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('reply-share-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-text')));
    await tester.pumpAndSettle();
    expect(shared.single, startsWith('وصل الرد التجريبي'));
    expect(shared.single, contains('تشات فليكس'));

    await tester.tap(find.byKey(const ValueKey('reply-share-0')));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.byKey(const ValueKey('share-image')));
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
    expect(pictures.single.mimeType, 'image/png');
    expect((await pictures.single.readAsBytes()).length, greaterThan(1000));
  });
}
