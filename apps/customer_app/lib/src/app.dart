import 'package:design_system/design_system.dart';
import 'package:api_client/api_client.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'features/agents/agent_employee_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/invoice/invoice_quote_screen.dart';
import 'features/security/app_lock.dart';
import 'features/settings/theme_settings.dart';
import 'features/updates/app_update_gate.dart';
import 'core/api_configuration.dart';

final _recoveryApi = ChatFlexApiClient(baseUrl: ApiConfiguration.baseUrl);

final _router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => const ChatScreen()),
    GoRoute(path: '/voice', redirect: (_, _) => '/'),
    GoRoute(path: '/agents', builder: (_, _) => const AgentEmployeeScreen()),
    GoRoute(path: '/invoice', builder: (_, _) => const InvoiceQuoteScreen()),
    GoRoute(
      path: '/reset-password',
      builder: (context, state) => PasswordRecoveryScreen(
        isReset: true,
        initialEmail: state.uri.queryParameters['email'] ?? '',
        resetToken: state.uri.queryParameters['token'] ?? '',
        requestLink: _recoveryApi.forgotPassword,
        resetPassword: _recoveryApi.resetPassword,
        onBack: () => context.go('/'),
      ),
    ),
    GoRoute(
      path: '/verify-email',
      builder: (context, state) => EmailVerificationScreen(
        verify: () => _recoveryApi.verifyEmail(state.uri.queryParameters),
        onBack: () => context.go('/'),
      ),
    ),
  ],
);

class ChatFlexApp extends StatefulWidget {
  const ChatFlexApp({super.key});

  @override
  State<ChatFlexApp> createState() => _ChatFlexAppState();
}

class _ChatFlexAppState extends State<ChatFlexApp> {
  late final ThemeSettings _settings;
  final _language = LanguageSettings(storageKey: 'chatflex_customer_language');
  final _lock = AppLockSettings();

  @override
  void initState() {
    super.initState();
    _settings = ThemeSettings()..load();
    _language.load();
    _lock.load();
  }

  @override
  void dispose() {
    _settings.dispose();
    _language.dispose();
    _lock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_settings, _language]),
    builder: (context, _) => LanguageSettingsScope(
      settings: _language,
      child: MaterialApp.router(
        title: 'ChatFlex',
        debugShowCheckedModeBanner: false,
        locale: _language.locale,
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        localizationsDelegates: const [
          ChatFlexLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        theme: ChatFlexTheme.light(),
        darkTheme: ChatFlexTheme.dark(),
        themeMode: _settings.mode,
        routerConfig: _router,
        builder: (context, child) => ThemeSettingsScope(
          settings: _settings,
          // Tapping anywhere that isn't a button or a field closes the
          // keyboard, on every screen.
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
            child: AppLockScope(
              settings: _lock,
              child: AppLockGate(
                settings: _lock,
                child: AppUpdateGate(child: child!),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
