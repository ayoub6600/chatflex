import 'package:flutter_test/flutter_test.dart';

import 'package:chatflex_admin/main.dart';
import 'package:api_client/api_client.dart';
import 'package:flutter/material.dart';
import 'package:shared_models/shared_models.dart';
import 'package:chatflex_admin/session/admin_api.dart';

class SessionApi extends AdminApi {
  bool signedIn = false;
  @override
  Future<Map<String, dynamic>> currentUser() async =>
      throw Exception('no session');
  @override
  Future<Map<String, dynamic>> login(String email, String password) async {
    signedIn = true;
    return {'name': 'المالك'};
  }

  @override
  Future<void> logout() async {
    signedIn = false;
  }

  @override
  Future<List<Map<String, dynamic>>> demoInvoices() async => [];
}

class CatalogApi extends ChatFlexApiClient {
  CatalogApi() : super(baseUrl: 'https://example.test');

  @override
  Future<List<ModelSummary>> modelCatalog() async => [
    const ModelSummary(
      id: 'openrouter/free',
      name: 'OpenRouter Free',
      provider: 'openrouter_free',
      description: 'تجريبي',
      capabilities: {AiCapability.text},
      relativeCost: 'free',
    ),
  ];
}

void main() {
  testWidgets('opens the ChatFlex owner dashboard', (tester) async {
    await tester.pumpWidget(
      MaterialApp(home: AdminDashboard(api: CatalogApi())),
    );
    await tester.pumpAndSettle();

    expect(find.text('أهلًا بك في لوحة ChatFlex'), findsOneWidget);
    expect(find.text('نظرة عامة'), findsOneWidget);

    await tester.tap(find.byTooltip('القائمة'));
    await tester.pumpAndSettle();
    expect(find.text('الموديلات'), findsOneWidget);
  });

  testWidgets('owner login gates the dashboard and logout clears it', (
    tester,
  ) async {
    final api = SessionApi();
    await tester.pumpWidget(ChatFlexAdminApp(api: api));
    await tester.pumpAndSettle();
    expect(find.text('مساحة المالك'), findsOneWidget);
    expect(find.text('أهلًا بك في لوحة ChatFlex'), findsNothing);
    await tester.enterText(
      find.byType(TextFormField).at(0),
      'owner@example.test',
    );
    await tester.enterText(find.byType(TextFormField).at(1), 'test-password');
    await tester.tap(find.text('دخول الإدارة'));
    await tester.pumpAndSettle();
    expect(api.signedIn, isTrue);
    expect(find.text('أهلًا بك في لوحة ChatFlex'), findsOneWidget);
    await tester.tap(find.byTooltip('تسجيل الخروج'));
    await tester.pumpAndSettle();
    expect(api.signedIn, isFalse);
    expect(find.text('مساحة المالك'), findsOneWidget);
  });

  testWidgets('displays the configured model catalog as read only', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AdminDashboard(api: CatalogApi())),
    );
    await tester.tap(find.text('الموديلات'));
    await tester.pumpAndSettle();
    expect(find.text('OpenRouter Free'), findsOneWidget);
    expect(find.text('مجاني'), findsOneWidget);
    expect(find.textContaining('عرض فقط'), findsOneWidget);
    await tester.tap(find.text('تحديث القائمة'));
    await tester.pumpAndSettle();
    expect(find.text('OpenRouter Free'), findsOneWidget);
  });
}
