import 'dart:typed_data';

import 'package:chatflex_admin/console/console_api.dart';
import 'package:chatflex_admin/console/nano_libo_page.dart';
import 'package:chatflex_admin/console/reports_page.dart';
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

  final uploaded = <String>[];

  final resolved = <String>[];

  @override
  Future<PageResult> safetyReports({
    String status = 'open',
    int page = 1,
  }) async => PageResult(
    items: status != 'open' || resolved.isNotEmpty
        ? const []
        : [
            {
              'id': 4,
              'kind': 'message',
              'reason': 'sexual',
              'note': 'مش لايق',
              'snapshot': 'رد فيه كلام مش لايق',
              'status': 'open',
              'created_at': '2026-12-21T10:00:00Z',
            },
          ],
    extra: {
      'summary': {
        'open': resolved.isEmpty ? 1 : 0,
        'refused_today': 3,
        'auto_suspended_week': 0,
      },
    },
  );

  @override
  Future<PageResult> safetyEvents({int page = 1}) async =>
      const PageResult(items: []);

  @override
  Future<void> resolveReport(int id, String action) async =>
      resolved.add('$id:$action');

  @override
  Future<Json> nanoLiboPhotos({String? category}) async => {
    'counts': {'food': uploaded.length, 'places': 0, 'clothing': 0, 'ads': 0},
    'total': uploaded.length,
    'first_goal': 300,
    'recent': const [],
  };

  final training = <String>[];

  @override
  Future<Json> nanoLiboTraining() async => {
    'pending': 2,
    'approved': 40,
    'new': 40,
    'minimum': 20,
    'min_new': 200,
    'every_days': 14,
    'waiting_for': 'photos',
    'active': false,
    'kaggle_ready': true,
    'hugging_face_ready': true,
    'fal_ready': true,
    'fal_training_wanted': false,
    'fal_compare_usd': 0.59,
    'runs': const [],
    'versions': [
      {
        'id': 5,
        'number': 2,
        'photos': 40,
        'status': 'candidate',
        'pairs': 1,
        'uploaded': true,
      },
      {
        'id': 4,
        'number': 1,
        'photos': 621,
        'status': 'candidate',
        'pairs': 0,
        'uploaded': true,
      },
    ],
  };

  @override
  Future<PageResult> nanoLiboSamples({
    String status = 'pending',
    int page = 1,
  }) async => const PageResult(
    total: 2,
    items: [
      {'id': 11, 'caption': 'bazeen', 'category': 'food'},
      {'id': 12, 'caption': 'medina', 'category': 'places'},
    ],
  );

  @override
  Future<void> reviewNanoLiboSamples(
    List<int> ids, {
    required bool approve,
    String? reason,
  }) async => training.add('${approve ? 'approve' : 'reject'}:$ids');

  @override
  Future<void> startNanoLiboTraining() async => training.add('train');

  @override
  Future<void> drawNanoLiboComparison(int id, num costUsd) async =>
      training.add('draw:$id:$costUsd');

  @override
  Future<Json> nanoLiboVersion(int id) async => {
    'id': id,
    'number': 2,
    'status': 'candidate',
    'prompts': ['Libyan red tea'],
  };

  @override
  Future<bool> chooseNanoLiboVersion(int id, String side) async {
    training.add('choose:$id:$side');
    return true;
  }

  @override
  Future<void> uploadNanoLiboPhoto({
    required String category,
    required String consent,
    String? note,
    required String name,
    required Uint8List bytes,
  }) async => uploaded.add('$category:$consent:$name');

  @override
  Future<Json> spend() async => {
    'deepseek': {
      'balance_usd': 0.5,
      'days_left': 3,
      'advice': 'top_up',
      'today': {'replies': 4, 'tokens': 1200, 'usd': 0.01},
      'month': {'replies': 90, 'tokens': 40000, 'usd': 0.2},
      'top_up_url': 'https://platform.deepseek.com/top_up',
    },
    'images': {
      'providers': [
        {
          'provider': 'nano_libo',
          'ready': false,
          'today': 0,
          'month': 0,
          'month_usd': 0,
        },
        {
          'provider': 'pollinations',
          'ready': true,
          'today': 2,
          'month': 9,
          'month_usd': 0,
        },
      ],
      'cloudflare': {'today': 12, 'daily_limit': 90, 'stopped': false},
      'gemini_budget_usd': null,
      'gemini_advice': 'ok',
    },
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

  testWidgets('nano libo page uploads picked pictures with their kind', (
    tester,
  ) async {
    _wide(tester);
    final console = FakeConsole();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: NanoLiboPage(
            api: console,
            pick: () async => [
              (name: 'a.jpg', bytes: Uint8List(3)),
              (name: 'b.jpg', bytes: Uint8List(3)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'لبسة'));
    await tester.tap(find.text('اختار صور وارفعها'));
    await tester.pumpAndSettle();
    expect(console.uploaded, ['clothing:mine:a.jpg', 'clothing:mine:b.jpg']);
    expect(find.text('وصلت 2 من 2'), findsOneWidget);
  });

  testWidgets('the owner reviews, trains, sees prices, and picks blind', (
    tester,
  ) async {
    _wide(tester);
    final console = FakeConsole();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(
          body: NanoLiboPage(api: console, pick: () async => const []),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.byKey(const ValueKey('sample-11')));
    await tap(find.text('وافق على 1'));
    await tap(find.text('اختار الكل'));
    await tap(find.text('وافق على 2'));
    expect(console.training, ['approve:[11]', 'approve:[11, 12]']);

    await tap(find.text('درّب توا (مجاني)'));
    expect(console.training.last, 'train');
    // Paid comparison pictures show their price and wait for a yes.
    await tap(find.textContaining('ارسم المقارنة'));
    expect(find.textContaining('0.59'), findsWidgets);
    expect(console.training.last, 'train');
    await tap(find.text('موافق، ارسم'));
    expect(console.training.last, 'draw:4:0.59');

    await tap(find.text('قارن'));
    expect(find.textContaining('Libyan red tea'), findsOneWidget);
    await tap(find.text('«ب» أحسن'));
    await tap(find.text('أكّد'));
    expect(console.training.last, 'choose:5:b');
    expect(find.textContaining('اخترت الجديدة'), findsOneWidget);
  });

  testWidgets('the owner removes a reported reply after confirming', (
    tester,
  ) async {
    _wide(tester);
    final console = FakeConsole();
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        home: Scaffold(body: ReportsPage(api: console)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('رد فيه كلام مش لايق'), findsOneWidget);
    await tester.tap(find.byKey(const Key('report-remove-4')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تأكيد'));
    await tester.pumpAndSettle();
    expect(console.resolved, ['4:remove']);
    expect(find.text('ما فيش بلاغات هنا.'), findsOneWidget);
  });
}
