import 'package:chatflex_admin/console/console_api.dart';
import 'package:chatflex_admin/main.dart';
import 'package:chatflex_admin/session/admin_api.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';

class _Admin extends AdminApi {
  @override
  Future<List<ModelSummary>> modelCatalog() async => [];
}

class FakeConsole extends ConsoleApi {
  FakeConsole() : super(_Admin());

  final calls = <String>[];
  bool suspended = false;

  Json get _user => {
    'id': 7,
    'name': 'سالم',
    'email': 'salem@example.test',
    'verified': false,
    'is_admin': false,
    'suspended': suspended,
    'suspended_reason': suspended ? 'إساءة' : null,
    'created_at': '2026-12-01T10:00:00Z',
    'conversations_count': 2,
    'units_remaining': 40,
  };

  @override
  Future<Json> spend({bool fresh = false}) async => {
    'deepseek': {
      'configured': true,
      'balance': {'total': 0.8, 'available': true, 'currency': 'USD'},
      'today_usd': 0.12, 'week_usd': 0.7, 'month_usd': 1.5,
      'requests_today': 40, 'days_left': 8, 'needs_top_up': true,
      'top_up_url': 'https://platform.deepseek.com/top_up',
    },
    'images': {
      'gemini_enabled': true, 'gemini_today': 2, 'gemini_month': 9,
      'gemini_month_usd': 0.6, 'budget_usd': null, 'over_budget': false,
      'pollinations_today': 1, 'pollinations_month': 30,
      'billing_url': 'https://aistudio.google.com/usage',
    },
    'others': [
      {'provider': 'openrouter_free', 'requests': 100, 'usd': 0},
    ],
    'daily': [],
  };

  @override
  Future<Json> overview() async => {
    'users': {
      'total': 12,
      'new_7d': 3,
      'verified': 10,
      'suspended': 0,
      'admins': 1,
    },
    'conversations': {
      'total': 30,
      'messages_today': 9,
      'requests_today': 9,
      'failed_today': 1,
    },
    'billing': {
      'active_subscriptions': 4,
      'revenue_30d_minor': 60000,
      'revenue_total_minor': 90000,
      'cards_unused': 20,
      'cards_redeemed': 5,
      'plans_enforced': true,
    },
    'teaching': {'pending_escalations': 2, 'active_lessons': 8},
    'ai': {
      'provider': 'deepseek',
      'platform_daily_limit': 40,
      'platform_attempts_today': 9,
    },
    'daily': [
      for (var day = 1; day <= 14; day++)
        {
          'day': '2026-11-${day.toString().padLeft(2, '0')}',
          'messages': day,
          'signups': day % 3,
        },
    ],
    'recent_users': [
      {
        'id': 7,
        'name': 'سالم',
        'email': 'salem@example.test',
        'created_at': '2026-12-01T10:00:00Z',
      },
    ],
    'recent_activity': [
      {
        'id': 1,
        'event': 'billing.plan.granted',
        'actor': 'أيوب',
        'created_at': '2026-12-01T10:00:00Z',
      },
    ],
  };

  @override
  Future<PageResult> users({
    String? search,
    String filter = 'all',
    int page = 1,
  }) async {
    calls.add('users:$search:$filter');
    return PageResult(items: [_user], total: 1);
  }

  @override
  Future<Json> user(int id) async => {
    ..._user,
    'wallet': {'units_remaining': 40, 'subscriptions': []},
    'subscriptions': [
      {
        'id': 3,
        'name_ar': 'الشهرية',
        'name_en': 'Monthly',
        'active': true,
        'ends_at': '2026-12-30T10:00:00Z',
        'units_granted': 100,
        'units_remaining': 40,
        'price_minor': 15000,
        'source': 'card',
        'source_ref': null,
      },
    ],
    'ledger': [
      {
        'id': 1,
        'kind': 'grant',
        'units': 100,
        'reason': 'plan:monthly:card',
        'created_at': '2026-12-01T10:00:00Z',
      },
    ],
    'conversations': [],
    'usage': {'requests': 60, 'input_tokens': 1000, 'output_tokens': 3000},
    'devices': 1,
  };

  @override
  Future<void> suspendUser(int id, String reason) async {
    calls.add('suspend:$id:$reason');
    suspended = true;
  }

  @override
  Future<void> adjustUnits(int id, int units, String reason) async =>
      calls.add('units:$id:$units:$reason');

  @override
  Future<PageResult> cards({
    String? batch,
    String status = 'all',
    int page = 1,
  }) async => PageResult(
    items: [
      {
        'id': 9,
        'batch': 'shop-1',
        'last4': '4321',
        'status': 'unused',
        'plan_name_ar': 'الشهرية',
        'plan_name_en': 'Monthly',
      },
    ],
    total: 1,
    extra: {
      'batches': [
        {'batch': 'shop-1', 'total': 10, 'unused': 9},
      ],
    },
  );

  @override
  Future<void> voidCard(int id) async => calls.add('void:$id');

  @override
  Future<PageResult> lypayRequests({
    String status = 'all',
    int page = 1,
  }) async => PageResult(
    items: [
      {
        'id': 3,
        'reference': 'LP2345ABCD',
        'status': 'sent',
        'user': {'id': 7, 'email': 'salem@example.test'},
        'plan_name_ar': 'أسبوعية',
        'plan_name_en': 'Weekly',
        'amount_minor': 5500,
        'duplicate_of': null,
        'reject_reason': null,
        'created_at': '2026-12-04T10:00:00Z',
      },
    ],
    total: 1,
  );

  @override
  Future<Json> lypaySettings() async => {
    'enabled': true,
    'bank_name': 'مصرف الجمهورية',
    'account_name': 'شات فليكس',
    'account_number': '123-456',
    'iban': null,
    'note': null,
  };

  @override
  Future<void> approveLypay(int id) async => calls.add('lypay-approve:$id');

  @override
  Future<Json> system() async => {
    'environment': 'production',
    'release': '20261203-1',
    'database': true,
    'mail_ready': false,
    'plans_enforced': true,
    'ai_provider': 'deepseek',
    'ai_fallbacks': ['openrouter_free'],
    'keys': {'openrouter': true, 'deepseek': true, 'openai': false},
    'features': {'realtime_voice': false},
    'admins': [
      {'id': 1, 'name': 'أيوب', 'email': 'owner@example.test'},
    ],
  };

  @override
  Future<void> changePassword({
    required String current,
    required String password,
  }) async => calls.add('password:$current:$password');
}

Widget _app(FakeConsole console) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: AdminDashboard(api: console.admin, console: console, userName: 'أيوب'),
);

void _wide(WidgetTester tester) {
  tester.view.physicalSize = const Size(1440, 1000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('overview shows live numbers and flags waiting questions', (
    tester,
  ) async {
    _wide(tester);
    await tester.pumpWidget(_app(FakeConsole()));
    await tester.pumpAndSettle();
    expect(find.text('12'), findsWidgets);
    expect(find.text('3 جدد هذا الأسبوع'), findsOneWidget);
    expect(find.text('مبيعات 30 يوم: 60 د.ل'), findsOneWidget);
    expect(find.text('أسئلة تنتظرك'), findsOneWidget);
    expect(find.text('منح باقة لعميل'), findsOneWidget);
    expect(find.text('محفظة DeepSeek'), findsOneWidget);
    expect(find.text('\$0.800'), findsOneWidget);
    expect(find.textContaining('رصيد DeepSeek قليل'), findsOneWidget);
    // Badge on the teaching item in the sidebar.
    expect(
      find.descendant(of: find.byType(Badge), matching: find.text('2')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'owner opens a user from the list and suspends them with a reason',
    (tester) async {
      _wide(tester);
      final console = FakeConsole();
      await tester.pumpWidget(_app(console));
      await tester.pumpAndSettle();
      await tester.tap(find.text('المستخدمين').first);
      await tester.pumpAndSettle();
      expect(find.text('salem@example.test', findRichText: true), findsNothing);
      expect(find.textContaining('salem@example.test'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, 'salem');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(console.calls, contains('users:salem:all'));

      await tester.tap(find.text('سالم').first);
      await tester.pumpAndSettle();
      expect(find.text('تفاصيل المستخدم'), findsOneWidget);
      expect(find.text('40 من 100 رسالة', findRichText: true), findsNothing);
      expect(find.textContaining('40 من 100 رسالة'), findsOneWidget);

      await tester.tap(find.text('إيقاف الحساب'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'إيقاف الحساب'));
      await tester.pumpAndSettle();
      expect(find.text('اكتب السبب'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField).last, 'إساءة');
      await tester.tap(find.widgetWithText(FilledButton, 'إيقاف الحساب'));
      await tester.pumpAndSettle();
      expect(console.calls, contains('suspend:7:إساءة'));
      expect(find.text('إعادة تفعيل الحساب'), findsOneWidget);
      expect(find.text('موقوف: إساءة'), findsOneWidget);

      await tester.tap(find.text('إضافة أو خصم رسائل'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, '-٥');
      await tester.tap(find.widgetWithText(FilledButton, 'تأكيد'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField).last, 'تصحيح');
      await tester.tap(find.widgetWithText(FilledButton, 'تأكيد'));
      await tester.pumpAndSettle();
      expect(console.calls, contains('units:7:-5:تصحيح'));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a lost card can be voided from the card inventory', (
    tester,
  ) async {
    _wide(tester);
    final console = FakeConsole();
    await tester.pumpWidget(_app(console));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الباقات والمبيعات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مخزون الكروت'));
    await tester.pumpAndSettle();
    expect(find.text('•••• 4321'), findsOneWidget);
    await tester.tap(find.byTooltip('إلغاء الكرت'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'إلغاء الكرت'));
    await tester.pumpAndSettle();
    expect(console.calls, contains('void:9'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a bank transfer is approved from the LYPay tab', (tester) async {
    _wide(tester);
    final console = FakeConsole();
    await tester.pumpWidget(_app(console));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الباقات والمبيعات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الواي باي'));
    await tester.pumpAndSettle();
    expect(find.textContaining('LP2345ABCD'), findsOneWidget);
    expect(find.text('123-456'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('lypay-approve-3')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'قبول وتفعيل الباقة'));
    await tester.pumpAndSettle();
    expect(console.calls, contains('lypay-approve:3'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings show server status and change the owner password', (
    tester,
  ) async {
    _wide(tester);
    final console = FakeConsole();
    await tester.pumpWidget(_app(console));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الإعدادات'));
    await tester.pumpAndSettle();
    expect(find.text('production'), findsOneWidget);
    expect(find.text('DeepSeek'), findsOneWidget);
    expect(find.text('DeepSeek: موجود'), findsOneWidget);
    await tester.tap(find.widgetWithText(OutlinedButton, 'تغيير كلمة المرور'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'old-password');
    await tester.enterText(fields.at(1), 'a-new-long-password');
    await tester.enterText(fields.at(2), 'different-password');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('كلمتا المرور غير متطابقتين'), findsOneWidget);
    await tester.enterText(fields.at(2), 'a-new-long-password');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(
      console.calls,
      contains('password:old-password:a-new-long-password'),
    );
    expect(tester.takeException(), isNull);
  });
}
