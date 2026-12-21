import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:shared_models/shared_models.dart';

import 'console/activity_page.dart';
import 'console/billing_section.dart';
import 'console/console_api.dart';
import 'console/console_text.dart';
import 'console/conversations_page.dart';
import 'console/nano_libo_page.dart';
import 'console/overview_page.dart';
import 'console/reports_page.dart';
import 'console/settings_page.dart';
import 'console/users_page.dart';
import 'session/admin_api.dart';
import 'session/admin_gate.dart';
import 'session/ai_settings_panel.dart';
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
    this.console,
    this.userName = '',
    this.onLogout,
  });
  final ChatFlexApiClient? api;

  /// Overrides the console endpoints (tests); defaults to one built on [api].
  final ConsoleApi? console;
  final String userName;
  final Future<void> Function()? onLogout;
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

enum _Section {
  overview,
  users,
  conversations,
  billing,
  models,
  teaching,
  activity,
  reports,
  nanoLibo,
  settings,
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
  late final ConsoleApi? _console =
      widget.console ?? (_api is AdminApi ? ConsoleApi(_api) : null);
  late Future<List<ModelSummary>> _models = _api.modelCatalog();
  late String _userName = widget.userName;
  _Section _selected = _Section.overview;
  int _pendingQuestions = 0;
  final _navigatorKeys = <_Section, GlobalKey<NavigatorState>>{};

  /// The live console needs the admin session; a plain API client only shows the preview.
  List<_Section> get _available => _console == null
      ? const [_Section.overview, _Section.models]
      : _Section.values;

  (String, IconData) _label(_Section section) {
    final tx = context.tx;
    final live = _console != null;
    return switch (section) {
      _Section.overview => (
        live ? tx.navOverview : context.l10n.overview,
        Icons.grid_view_rounded,
      ),
      _Section.users => (tx.navUsers, Icons.people_outline_rounded),
      _Section.conversations => (tx.navConversations, Icons.forum_outlined),
      _Section.billing => (tx.navBilling, Icons.workspace_premium_outlined),
      _Section.models => (
        live ? tx.navModels : context.l10n.models,
        Icons.auto_awesome_outlined,
      ),
      _Section.teaching => (tx.navTeaching, Icons.school_outlined),
      _Section.activity => (tx.navActivity, Icons.history_rounded),
      _Section.reports => (
        tx.ar ? 'البلاغات' : 'Reports',
        Icons.flag_outlined,
      ),
      _Section.nanoLibo => (
        tx.ar ? 'صور نانو ليبو' : 'Nano Libo pictures',
        Icons.add_photo_alternate_outlined,
      ),
      _Section.settings => (tx.navSettings, Icons.settings_outlined),
    };
  }

  void _go(_Section section) {
    if (section == _selected) {
      _navigatorKeys[section]?.currentState?.popUntil((route) => route.isFirst);
    }
    setState(() => _selected = section);
  }

  void _openUser(int id) {
    final console = _console;
    if (console == null) return;
    setState(() => _selected = _Section.users);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final navigator = _navigatorKeys[_Section.users]?.currentState;
      if (navigator != null) {
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => UserDetailPage(api: console, userId: id),
          ),
        );
      }
    });
  }

  Widget _sidebar({bool drawer = false}) => Container(
    width: 256,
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
                for (final section in _available)
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                    child: Material(
                      color: Colors.transparent,
                      child: ListTile(
                        dense: true,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                        selected: _selected == section,
                        selectedTileColor: ChatFlexColors.orange.withValues(
                          alpha: .15,
                        ),
                        iconColor: _selected == section
                            ? ChatFlexColors.orange
                            : Colors.white54,
                        textColor: _selected == section
                            ? Colors.white
                            : Colors.white70,
                        leading: Icon(_label(section).$2, size: 20),
                        title: Text(
                          _label(section).$1,
                          style: TextStyle(fontSize: 13),
                        ),
                        trailing:
                            section == _Section.teaching &&
                                _pendingQuestions > 0
                            ? Badge(
                                label: Text('$_pendingQuestions'),
                                backgroundColor: ChatFlexColors.orange,
                              )
                            : null,
                        onTap: () {
                          _go(section);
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
              _userName.isEmpty ? context.l10n.preview : _userName,
              style: TextStyle(color: Colors.white, fontSize: 13),
            ),
            subtitle: Text(
              _console == null
                  ? context.l10n.developmentEnvironment
                  : context.tx.ownerRole,
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
        ],
      ),
    ),
  );

  /// Each section keeps its own navigator, so detail pages open inside the console frame.
  Widget _sectionBody(_Section section) {
    final console = _console;
    if (console == null) {
      return section == _Section.models ? _modelCatalog() : _preview();
    }
    final page = switch (section) {
      _Section.overview => OverviewPage(
        api: console,
        onNavigate: (destination) => _go(switch (destination) {
          ConsoleDestination.users => _Section.users,
          ConsoleDestination.conversations => _Section.conversations,
          ConsoleDestination.billing => _Section.billing,
          ConsoleDestination.teaching => _Section.teaching,
          ConsoleDestination.activity => _Section.activity,
          ConsoleDestination.models => _Section.models,
        }),
        onOpenUser: _openUser,
        onLoaded: (data) {
          final pending =
              (data['teaching'] as Map)['pending_escalations'] as int? ?? 0;
          if (mounted && pending != _pendingQuestions) {
            setState(() => _pendingQuestions = pending);
          }
        },
      ),
      _Section.users => UsersPage(api: console),
      _Section.conversations => ConversationsPage(api: console),
      _Section.billing => BillingSection(api: console),
      _Section.models => _modelCatalog(),
      _Section.teaching => TeachingPanel(api: console.admin),
      _Section.activity => ActivityPage(api: console),
      _Section.reports => ReportsPage(api: console),
      _Section.nanoLibo => NanoLiboPage(api: console),
      _Section.settings => SettingsPage(
        api: console,
        userName: _userName,
        onNameChanged: (name) => setState(() => _userName = name),
      ),
    };
    final key = _navigatorKeys.putIfAbsent(
      section,
      GlobalKey<NavigatorState>.new,
    );
    return NavigatorPopHandler(
      onPopWithResult: (_) => key.currentState?.maybePop(),
      child: Navigator(
        key: key,
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (_) =>
              Material(type: MaterialType.transparency, child: page),
        ),
      ),
    );
  }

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
                              _label(_selected).$1,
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
                                color: _console == null
                                    ? ChatFlexColors.orange
                                    : Color(0xFF1E8E5A),
                              ),
                              label: Text(
                                _console == null
                                    ? context.l10n.demo
                                    : context.tx.liveData,
                              ),
                            ),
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
                      child: IndexedStack(
                        index: _available.indexOf(_selected),
                        children: [
                          for (final section in _available)
                            section == _selected ||
                                    _navigatorKeys.containsKey(section)
                                ? _sectionBody(section)
                                : const SizedBox.shrink(),
                        ],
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

  /// Shown when the dashboard runs without an admin session (design preview).
  Widget _preview() => ListView(
    padding: EdgeInsets.all(24),
    children: [
      Text(
        context.l10n.dashboardWelcome,
        style: Theme.of(context).textTheme.headlineSmall
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      SizedBox(height: 6),
      Text(context.l10n.dashboardIntro),
    ],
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
}
