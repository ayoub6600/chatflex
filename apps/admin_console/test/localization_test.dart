import 'package:chatflex_admin/main.dart';
import 'package:chatflex_admin/session/admin_api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _AdminApi extends AdminApi {
  int signIns = 0;
  @override
  Future<Map<String, dynamic>> currentUser() async => throw Exception('Guest');
  @override
  Future<Map<String, dynamic>> login(String email, String password) async {
    signIns++;
    return {'name': 'أيوب'};
  }

  @override
  Future<void> logout() async {}
  @override
  Future<List<Map<String, dynamic>>> demoInvoices() async => [];
  @override
  Future<List<ModelSummary>> modelCatalog() async => [];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'owner can change language before login and retain their session',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = _AdminApi();
      await tester.pumpWidget(ChatFlexAdminApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('اللغة'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<String> && widget.value == 'en',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Owner workspace'), findsOneWidget);
      await tester.tap(find.text('Sign in to Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email address'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
      await tester.tap(find.byTooltip('Language'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<String> && widget.value == 'ar',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('اكتب بريدًا صحيحًا'), findsOneWidget);
      expect(find.text('Enter a valid email address'), findsNothing);
      await tester.tap(find.byTooltip('اللغة'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<String> && widget.value == 'en',
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'owner@example.test',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'test-password');
      await tester.tap(find.text('Sign in to Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Welcome to ChatFlex Admin'), findsOneWidget);
      expect(find.text('أيوب'), findsOneWidget);
      expect(
        Directionality.of(
          tester.element(find.text('Welcome to ChatFlex Admin')),
        ),
        TextDirection.ltr,
      );
      await tester.tap(find.text('Models'));
      await tester.pumpAndSettle();
      expect(find.text('No models are configured yet.'), findsOneWidget);
      await tester.tap(find.byTooltip('Language'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is CheckedPopupMenuItem<String> && widget.value == 'ar',
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('لا توجد موديلات مهيأة حاليًا.'), findsOneWidget);
      expect(find.text('أيوب'), findsOneWidget);
      expect(api.signIns, 1);
      await tester.tap(find.byTooltip('تسجيل الخروج'));
      await tester.pumpAndSettle();
      expect(find.text('مساحة المالك'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'English dashboard fits a narrow browser and restores preference',
    (tester) async {
      SharedPreferences.setMockInitialValues({'chatflex_admin_language': 'en'});
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(ChatFlexAdminApp(api: _AdminApi()));
      await tester.pumpAndSettle();
      expect(find.text('Owner workspace'), findsOneWidget);
      await tester.enterText(
        find.byType(TextFormField).at(0),
        'owner@example.test',
      );
      await tester.enterText(find.byType(TextFormField).at(1), 'test-password');
      await tester.ensureVisible(find.text('Sign in to Admin'));
      await tester.tap(find.text('Sign in to Admin'));
      await tester.pumpAndSettle();
      expect(find.text('Overview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
