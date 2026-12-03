import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_models/shared_models.dart';

import 'session/admin_api.dart';
import 'session/admin_gate.dart';
import 'session/ai_settings_panel.dart';
import 'session/billing_panel.dart';
import 'session/teaching_panel.dart';

void main() => runApp(ChatFlexAdminApp());

class ChatFlexAdminApp extends StatefulWidget {
  const ChatFlexAdminApp({super.key, this.api});
  final AdminApi? api;
  @override
  State<ChatFlexAdminApp> createState() => _ChatFlexAdminAppState();
}

class _ChatFlexAdminAppState extends State<ChatFlexAdminApp> {
  late final AdminApi _api = widget.api ?? AdminApi();
  final _language = LanguageSettings(storageKey: 'chatflex_admin_language');

  @override
  void initState() {
    super.initState();
    _language.load();
  }

  @override
  void dispose() {
    _language.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _language,
    builder: (context, _) => LanguageSettingsScope(
      settings: _language,
      child: MaterialApp(
        title: 'ChatFlex Admin',
        debugShowCheckedModeBanner: false,
        locale: _language.locale,
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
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
      ),
    ),
  );
}

class AdminDashboard extends StatefulWidget {
  const AdminDashboard({
    super.key,
    this.api,
    this.userName = '',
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
        baseUrl: String.fromEnvironment(
          'CHATFLEX_API_URL',
          defaultValue: 'http://127.0.0.1:8000',
        ),
      );
  late Future<List<Map<String, dynamic>>> _operations = _api.demoInvoices();
  late Future<List<ModelSummary>> _models = _api.modelCatalog();
  int _selected = 0;
  List<(String, IconData)> get _sections => [
    (context.l10n.overview, Icons.grid_view_rounded),
    (context.l10n.operations, Icons.receipt_long_outlined),
    (context.l10n.users, Icons.people_outline_rounded),
    (context.l10n.models, Icons.auto_awesome_outlined),
    (context.l10n.plansUsage, Icons.donut_small_rounded),
    (context.l10n.agents, Icons.support_agent_outlined),
    (context.l10n.settings, Icons.settings_outlined),
    (context.l10n.teaching, Icons.school_outlined),
  ];

  Widget _sidebar({bool drawer = false}) => Container(
    width: 250,
    color: Color(0xFF191716),
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 24, 20, 28),
            child: Row(
              children: [
                ChatFlexMark(size: 42, backgroundColor: Color(0xFF2B2623)),
                SizedBox(width: 12),
                Expanded(
                  child: Column(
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
                        context.l10n.adminWorkspace,
                        style: TextStyle(color: Colors.white54, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 22),
            child: Text(
              context.l10n.administration,
              style: TextStyle(color: Colors.white38, fontSize: 11),
            ),
          ),
          SizedBox(height: 10),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                for (var index = 0; index < _sections.length; index++)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 2),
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
                        textColor: _selected == index
                            ? Colors.white
                            : Colors.white70,
                        leading: Icon(_sections[index].$2, size: 20),
                        title: Text(
                          _sections[index].$1,
                          style: TextStyle(fontSize: 13),
                        ),
                        onTap: () {
                          setState(() => _selected = index);
                          if (drawer) Navigator.pop(context);
                        },
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Divider(color: Colors.white12),
          ListTile(
            leading: CircleAvatar(
              backgroundColor: Color(0xFF493026),
              child: Icon(Icons.person_outline, color: Colors.white),
            ),
            title: Text(
              widget.userName.isEmpty ? context.l10n.preview : widget.userName,
              style: TextStyle(color: Colors.white, fontSize: 13),
            ),
            subtitle: Text(
              context.l10n.developmentEnvironment,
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
                      padding: EdgeInsets.symmetric(horizontal: wide ? 24 : 12),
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
                                tooltip: context.l10n.menu,
                                onPressed: () =>
                                    Scaffold.of(context).openDrawer(),
                                icon: Icon(Icons.menu),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              _sections[_selected].$1,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 18,
                              ),
                            ),
                          ),
                          const LanguageMenu(),
                          if (wide)
                            Chip(
                              avatar: Icon(
                                Icons.circle,
                                size: 9,
                                color: ChatFlexColors.orange,
                              ),
                              label: Text(context.l10n.demo),
                            ),
                          if (wide) ...[
                            SizedBox(width: 12),
                            CircleAvatar(child: Icon(Icons.person_outline)),
                          ],
                          if (widget.onLogout != null)
                            IconButton(
                              tooltip: context.l10n.logout,
                              onPressed: widget.onLogout,
                              icon: Icon(Icons.logout),
                            ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _selected == 7 && _api is AdminApi
                          ? TeachingPanel(api: _api)
                          : _selected == 4 && _api is AdminApi
                          ? BillingPanel(api: _api)
                          : _selected == 3
                          ? _modelCatalog()
                          : _selected == 0 || _selected == 1
                          ? ListView(
                              padding: EdgeInsets.all(wide ? 32 : 18),
                              children: [
                                if (_selected == 0) ...[
                                  Text(
                                    context.l10n.dashboardWelcome,
                                    style: Theme.of(context)
                                        .textTheme
                                        .headlineSmall
                                        ?.copyWith(fontWeight: FontWeight.w800),
                                  ),
                                  SizedBox(height: 6),
                                  Text(
                                    context.l10n.dashboardIntro,
                                    style: TextStyle(
                                      color: scheme.onSurfaceVariant,
                                    ),
                                  ),
                                  SizedBox(height: 26),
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
                                            context.l10n.users,
                                            '—',
                                            context.l10n.accountsPending,
                                          ),
                                          _metric(
                                            width,
                                            Icons.chat_bubble_outline,
                                            context.l10n.conversations,
                                            '—',
                                            context
                                                .l10n
                                                .conversationMetricsPending,
                                          ),
                                          _metric(
                                            width,
                                            Icons.receipt_long_outlined,
                                            context.l10n.demoOperations,
                                            '—',
                                            context.l10n.liveLogBelow,
                                          ),
                                          _metric(
                                            width,
                                            Icons
                                                .account_balance_wallet_outlined,
                                            context.l10n.revenue,
                                            '—',
                                            context.l10n.paymentsDisconnected,
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                  SizedBox(height: 28),
                                ],
                                Card(
                                  child: Padding(
                                    padding: EdgeInsets.all(20),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    context
                                                        .l10n
                                                        .recentOperations,
                                                    style: TextStyle(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      fontSize: 18,
                                                    ),
                                                  ),
                                                  SizedBox(height: 4),
                                                  Text(
                                                    context.l10n.localDemoData,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            IconButton(
                                              tooltip: context.l10n.refresh,
                                              onPressed: () => setState(() {
                                                _operations = _api
                                                    .demoInvoices();
                                              }),
                                              icon: Icon(Icons.refresh),
                                            ),
                                          ],
                                        ),
                                        Divider(height: 32),
                                        FutureBuilder<
                                          List<Map<String, dynamic>>
                                        >(
                                          future: _operations,
                                          builder: (context, snapshot) {
                                            if (snapshot.connectionState !=
                                                ConnectionState.done) {
                                              return LinearProgressIndicator();
                                            }
                                            if (snapshot.hasError) {
                                              return Text(
                                                context
                                                    .l10n
                                                    .operationsLoadError,
                                              );
                                            }
                                            final items = snapshot.data ?? [];
                                            if (items.isEmpty) {
                                              return Text(
                                                context.l10n.noDemoOperations,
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
                                                      child: Icon(
                                                        Icons
                                                            .receipt_long_outlined,
                                                        color: ChatFlexColors
                                                            .orangeStrong,
                                                      ),
                                                    ),
                                                    title: Text(
                                                      context.l10n
                                                          .demoOperation(
                                                            item['id']
                                                                as Object,
                                                          ),
                                                    ),
                                                    subtitle: Text(
                                                      context.l10n.balanceAfter(
                                                        item['balance_after']
                                                            as Object,
                                                      ),
                                                    ),
                                                    trailing: Text(
                                                      context.l10n
                                                          .unitsDeducted(
                                                            item['units']
                                                                as Object,
                                                          ),
                                                      style: TextStyle(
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
                                  SizedBox(height: 16),
                                  Text(
                                    _sections[_selected].$1,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge,
                                  ),
                                  SizedBox(height: 8),
                                  Text(
                                    context.l10n.pageInDevelopment,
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
    padding: EdgeInsets.all(24),
    children: [
      if (_api is AdminApi) ...[
        AiSettingsPanel(
          api: _api,
          onSaved: () => setState(() => _models = _api.modelCatalog()),
        ),
        const SizedBox(height: 24),
      ],
      Text(
        context.l10n.serverModels,
        style: Theme.of(context).textTheme.headlineSmall,
      ),
      SizedBox(height: 8),
      Text(context.l10n.catalogReadOnly),
      SizedBox(height: 16),
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: () => setState(() {
            _models = _api.modelCatalog();
          }),
          icon: Icon(Icons.refresh),
          label: Text(context.l10n.refreshCatalog),
        ),
      ),
      SizedBox(height: 12),
      FutureBuilder<List<ModelSummary>>(
        future: _models,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return LinearProgressIndicator();
          }
          if (snapshot.hasError) {
            return Text(context.l10n.modelsLoadError);
          }
          final models = snapshot.data ?? [];
          if (models.isEmpty) {
            return Text(context.l10n.noModels);
          }
          return Column(
            children: [
              for (final model in models)
                Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      child: Icon(Icons.auto_awesome_outlined),
                    ),
                    title: Text(model.name),
                    subtitle: Text(
                      '${model.provider} · ${_modelDescription(model)}',
                    ),
                    trailing: Text(switch (model.relativeCost) {
                      'free' => context.l10n.free,
                      'included' => context.l10n.demo,
                      'disabled' => context.l10n.unavailable,
                      _ => context.l10n.providerDependent,
                    }),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );

  String _modelDescription(ModelSummary model) =>
      switch ((model.provider, model.id)) {
        ('mock', 'chatflex-balanced') => context.l10n.modelLocalDescription,
        ('mock', 'chatflex-live-preview') => context.l10n.modelVoiceDescription,
        ('openai', _) => context.l10n.modelOpenAiDescription,
        ('openrouter_free', _) => context.l10n.modelFreeDescription,
        ('deepseek', _) => context.l10n.modelOpenAiDescription,
        _ => model.description,
      };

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
        padding: EdgeInsets.all(18),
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
            SizedBox(height: 18),
            Text(
              value,
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 5),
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
