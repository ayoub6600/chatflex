import 'package:chatflex_admin/session/admin_api.dart';
import 'package:chatflex_admin/session/ai_settings_panel.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';

class _SettingsApi extends AdminApi {
  int revision = 1;
  bool conflict = false;
  bool failLoad = false;
  final updates = <Map<String, dynamic>>[];
  AiRuntimeSettings _settings() => AiRuntimeSettings(
    provider: 'mock',
    freeModel: 'openrouter/free',
    maxOutputTokens: 512,
    platformDailyLimit: 40,
    accountDailyLimit: 5,
    revision: revision,
    storageReady: true,
    freeKeyConfigured: false,
    liveActivationAllowed: false,
    platformAttemptsToday: 0,
    mailReady: false,
  );
  @override
  Future<AiRuntimeSettings> aiSettings() async {
    if (failLoad) throw Exception('offline');
    return _settings();
  }

  @override
  Future<AiRuntimeSettings> updateAiSettings(
    Map<String, dynamic> settings,
  ) async {
    updates.add(settings);
    revision++;
    if (conflict) {
      conflict = false;
      throw DioException(
        requestOptions: RequestOptions(path: '/settings'),
        response: Response(
          requestOptions: RequestOptions(path: '/settings'),
          statusCode: 409,
        ),
      );
    }
    return _settings();
  }
}

Widget _app(_SettingsApi api, String locale) => MaterialApp(
  locale: Locale(locale),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  theme: ChatFlexTheme.light(),
  home: Scaffold(
    body: SingleChildScrollView(child: AiSettingsPanel(api: api)),
  ),
);

void main() {
  for (final locale in ['ar', 'en']) {
    testWidgets(
      'provider settings fit a narrow $locale screen and report missing readiness',
      (tester) async {
        tester.view.physicalSize = const Size(320, 740);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final api = _SettingsApi();
        await tester.pumpWidget(_app(api, locale));
        await tester.pumpAndSettle();
        expect(
          find.text(
            locale == 'ar'
                ? 'مفتاح OpenRouter مطلوب على السيرفر'
                : 'OpenRouter key needed on the server',
          ),
          findsOneWidget,
        );
        final save = find.widgetWithText(
          FilledButton,
          locale == 'ar' ? 'حفظ إعدادات المساعد' : 'Save assistant settings',
        );
        await tester.ensureVisible(save);
        await tester.tap(save);
        await tester.pumpAndSettle();
        expect(
          find.text(
            locale == 'ar'
                ? 'تطبيق إعدادات المساعد؟'
                : 'Apply assistant settings?',
          ),
          findsOneWidget,
        );
        await tester.tap(find.text(locale == 'ar' ? 'إلغاء' : 'Cancel'));
        await tester.pumpAndSettle();
        expect(api.updates, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Arabic numeric input is validated and saved only after confirmation',
    (tester) async {
      final api = _SettingsApi();
      await tester.pumpWidget(_app(api, 'en'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('account-limit')));
      await tester.enterText(find.byKey(const ValueKey('account-limit')), '٣');
      final save = find.widgetWithText(FilledButton, 'Save assistant settings');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(api.updates, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      expect(api.updates.single['account_daily_limit'], 3);
      expect(api.updates.single['revision'], 1);
      expect(find.text('Assistant settings applied.'), findsOneWidget);
    },
  );

  testWidgets(
    'a conflicting revision blocks another save until settings are reloaded',
    (tester) async {
      final api = _SettingsApi()..conflict = true;
      await tester.pumpWidget(_app(api, 'en'));
      await tester.pumpAndSettle();
      var save = find.widgetWithText(FilledButton, 'Save assistant settings');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      expect(
        find.text('Settings changed in another session. Reload before saving.'),
        findsOneWidget,
      );
      expect(tester.widget<FilledButton>(save).onPressed, isNull);
      await tester.ensureVisible(find.text('Reload settings'));
      await tester.tap(find.text('Reload settings'));
      await tester.pumpAndSettle();
      save = find.widgetWithText(FilledButton, 'Save assistant settings');
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Apply'));
      await tester.pumpAndSettle();
      expect(api.updates.last['revision'], 2);
    },
  );
}
