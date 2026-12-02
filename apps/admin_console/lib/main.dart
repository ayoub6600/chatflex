import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_models/shared_models.dart';

import 'session/admin_api.dart';
import 'session/admin_gate.dart';

void main() => runApp(const ChatFlexAdminApp());

class ChatFlexAdminApp extends StatefulWidget {
  const ChatFlexAdminApp({super.key, this.api});
  final AdminApi? api;
  @override
  State<ChatFlexAdminApp> createState() => _ChatFlexAdminAppState();
}

class _ChatFlexAdminAppState extends State<ChatFlexAdminApp> {
  late final AdminApi _api = widget.api ?? AdminApi();
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ChatFlex Admin',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar', 'LY'),
    supportedLocales: const [Locale('ar', 'LY'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ChatFlexTheme.light(),
    darkTheme: ChatFlexTheme.dark(),
    home: AdminGate(
      api: _api,
      dashboard: (user, logout) => AdminDashboard(
        api: _api,
        userName: user['name'] as String,
        onLogout: logout,
      ),
    ),
  );
}

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({
    super.key,
    this.api,
    this.userName = 'معاينة',
    this.onLogout,
  });
  final ChatFlexApiClient? api;
  final String userName;
  final Future<void> Function()? onLogout;
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _AdminDashboardState extends State<AdminDashboard> {
  late final _api =
      widget.api ??
      ChatFlexApiClient(
        baseUrl: const String.fromEnvironment(
          'CHATFLEX_API_URL',
          defaultValue: 'http://127.0.0.1:8000',
        ),
      );
  late Future<List<Map<String, dynamic>>> _operations = _api.demoInvoices();
  late Future<List<ModelSummary>> _models = _api.modelCatalog();
  int _selected = 0;
  final _sections = const [
    ('نظرة عامة', Icons.grid_view_rounded),
    ('العمليات', Icons.receipt_long_outlined),
    ('المستخدمون', Icons.people_outline_rounded),
    ('الموديلات', Icons.auto_awesome_outlined),
    ('الباقات والاستخدام', Icons.donut_small_rounded),
    ('الموظفون الذكيون', Icons.support_agent_outlined),
    ('الإعدادات', Icons.settings_outlined),
  ];

  Widget _sidebar({bool drawer = false}) => Container(
    width: 250,
    color: const Color(0xFF191716),
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 24, 20, 28),
            child: Row(
              children: [
                ChatFlexMark(size: 42, backgroundColor: Color(0xFF2B2623)),
                SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ChatFlex',
                      textDirection: TextDirection.ltr,
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                    Text(
                      'مساحة الإدارة',
                      style: TextStyle(color: Colors.white54, fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              'الإدارة',
              style: TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ),
          const SizedBox(height: 10),
          for (var index = 0; index < _sections.length; index++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              child: Material(
                color: Colors.transparent,
                child: ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13),
                  ),
                  selected: _selected == index,
                  selectedTileColor: ChatFlexColors.orange.withValues(
                    alpha: .15,
                  ),
                  iconColor: _selected == index
                      ? ChatFlexColors.orange
                      : Colors.white54,
                  textColor: _selected == index ? Colors.white : Colors.white70,
                  leading: Icon(_sections[index].$2, size: 20),
                  title: Text(
                    _sections[index].$1,
                    style: const TextStyle(fontSize: 13),
                  ),
                  onTap: () {
                    setState(() => _selected = index);
                    if (drawer) Navigator.pop(context);
                  },
                ),
              ),
            ),
          const Spacer(),
          const Divider(color: Colors.white12),
          ListTile(
            leading: const CircleAvatar(
              backgroundColor: Color(0xFF493026),
              child: Icon(Icons.person_outline, color: Colors.white),
            ),
            title: Text(
              widget.userName,
              style: const TextStyle(color: Colors.white, fontSize: 13),
            ),
            subtitle: const Text(
              'بيئة تجريبية',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final wide = constraints.maxWidth >= 850;
      final scheme = Theme.of(context).colorScheme;
      return Scaffold(
        drawer: wide ? null : Drawer(child: _sidebar(drawer: true)),
        body: SafeArea(
          child: Row(
            children: [
              if (wide) _sidebar(),
              Expanded(
                child: Column(
                  children: [
                    Container(
                      height: 72,
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      decoration: BoxDecoration(
                        border: Border(
                          bottom: BorderSide(
                            color: scheme.outline.withValues(alpha: .35),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (!wide)
                            Builder(
                              builder: (context) => IconButton(
                                tooltip: 'القائمة',
                                onPressed: () =>
                                    Scaffold.of(context).openDrawer(),
                                icon: const Icon(Icons.menu),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              _sections[_selected].$1,
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          const Chip(
                            avatar: Icon(
                              Icons.circle,
                              size: 9,
                              color: ChatFlexColors.orange,
                            ),
                            label: Text('تجريبي'),
                          ),
                          const SizedBox(width: 12),
                          const CircleAvatar(child: Icon(Icons.person_outline)),
                          if (widget.onLogout != null)
                            IconButton(
                              tooltip: 'تسجيل الخروج',
                              onPressed: widget.onLogout,
                              icon: const Icon(Icons.logout),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _selected == 3
                          ? _modelCatalog()
                          : _selected == 0 || _selected == 1
                          ? ListView(
                              padding: EdgeInsets.all(wide ? 32 : 18),
                              children: [
                                if (_selected == 0) ...[
                                  Text(
                                    'أهلًا بك في لوحة ChatFlex',
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'تابع نشاط المنصة وعملياتها من مكان واحد.',
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 26),
                                  LayoutBuilder(
                                    builder: (context, box) {
                                      final width = box.maxWidth >= 900
                                          ? (box.maxWidth - 36) / 4
                                          : box.maxWidth >= 500
                                          ? (box.maxWidth - 12) / 2
                                          : box.maxWidth;
                                      return Wrap(
                                        spacing: 12,
                                        runSpacing: 12,
                                        children: [
                                          _metric(
                                            width,
                                            Icons.people_outline,
                                            'المستخدمون',
                                            '—',
                                            'تتوفر بعد ربط الحسابات',
                                          ),
                                          _metric(
                                            width,
                                            Icons.chat_bubble_outline,
                                            'المحادثات',
                                            '—',
                                            'تتوفر بعد حفظ المحادثات',
                                          ),
                                          _metric(
                                            width,
                                            Icons.receipt_long_outlined,
                                            'العمليات التجريبية',
                                            '—',
                                            'السجل المباشر بالأسفل',
                                          ),
                                          _metric(
                                            width,
                                            Icons
                                                .account_balance_wallet_outlined,
                                            'الإيراد',
                                            '—',
                                            'الدفع غير متصل',
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                  const SizedBox(height: 28),
                                ],
                                Card(
                                  child: Padding(
                                    padding: const EdgeInsets.all(20),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'العمليات الأخيرة',
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 18,
                                                    ),
                                                  ),
                                                  SizedBox(height: 4),
                                                  Text(
                                                    'بيانات تجريبية من الخادم المحلي',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: 'تحديث',
                                              onPressed: () => setState(() {
                                                _operations = _api
                                                    .demoInvoices();
                                              }),
                                              icon: const Icon(Icons.refresh),
                                            ),
                                          ],
                                        ),
                                        const Divider(height: 32),
                                        FutureBuilder<
                                          List<Map<String, dynamic>>
                                        >(
                                          future: _operations,
                                          builder: (context, snapshot) {
                                            if (snapshot.connectionState !=
                                                ConnectionState.done) {
                                              return const LinearProgressIndicator();
                                            }
                                            if (snapshot.hasError) {
                                              return const Text(
                                                'تعذّر تحميل العمليات. تأكد من تشغيل الخادم المحلي.',
                                              );
                                            }
                                            final items = snapshot.data ?? [];
                                            if (items.isEmpty) {
                                              return const Text(
                                                'لا توجد عمليات تجريبية بعد.',
                                              );
                                            }
                                            return Column(
                                              children: [
                                                for (final item in items)
                                                  ListTile(
                                                    contentPadding:
                                                        EdgeInsets.zero,
                                                    leading: CircleAvatar(
                                                      backgroundColor:
                                                          ChatFlexColors.orange
                                                              .withValues(
                                                                alpha: .12,
                                                              ),
                                                      child: const Icon(
                                                        Icons
                                                            .receipt_long_outlined,
                                                        color: ChatFlexColors
                                                            .orangeStrong,
                                                      ),
                                                    ),
                                                    title: Text(
                                                      'عملية تجريبية #${item['id']}',
                                                    ),
                                                    subtitle: Text(
                                                      'الرصيد بعد العملية: ${item['balance_after']} وحدة',
                                                    ),
                                                    trailing: Text(
                                                      '−${item['units']} وحدة',
                                                      style: const TextStyle(
                                                        fontWeight:
                                                            FontWeight.w700,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            );
                                          },
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            )
                          : Center(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _sections[_selected].$2,
                                    size: 42,
                                    color: scheme.onSurfaceVariant,
                                  ),
                                  const SizedBox(height: 16),
                                  Text(
                                    _sections[_selected].$1,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'هذه الصفحة قيد التطوير.',
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  Widget _modelCatalog() => ListView(
    padding: const EdgeInsets.all(24),
    children: [
      Text(
        'الموديلات المتاحة من الخادم',
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      const SizedBox(height: 8),
      const Text(
        'عرض فقط؛ التحكم في المزوّدين والمفاتيح والباقات لم يُربط بعد.',
      ),
      const SizedBox(height: 16),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: () => setState(() {
            _models = _api.modelCatalog();
          }),
          icon: const Icon(Icons.refresh),
          label: const Text('تحديث القائمة'),
        ),
      ),
      const SizedBox(height: 12),
      FutureBuilder<List<ModelSummary>>(
        future: _models,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return const Text(
              'تعذّر تحميل الموديلات. تحقق من اتصال الخادم ثم أعد المحاولة.',
            );
          }
          final models = snapshot.data ?? [];
          if (models.isEmpty) {
            return const Text('لا توجد موديلات مهيأة حاليًا.');
          }
          return Column(
            children: [
              for (final model in models)
                Card(
                  child: ListTile(
                    leading: const CircleAvatar(
                      child: Icon(Icons.auto_awesome_outlined),
                    ),
                    title: Text(model.name),
                    subtitle: Text('${model.provider} · ${model.description}'),
                    trailing: Text(switch (model.relativeCost) {
                      'free' => 'مجاني',
                      'included' => 'تجريبي',
                      'disabled' => 'غير متاح',
                      _ => 'حسب المزوّد',
                    }),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );

  Widget _metric(
    double width,
    IconData icon,
    String label,
    String value,
    String note,
  ) => SizedBox(
    width: width,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ),
                Icon(icon, color: ChatFlexColors.orangeStrong, size: 20),
              ],
            ),
            const SizedBox(height: 18),
            Text(
              value,
              style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 5),
            Text(
              note,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 11,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
