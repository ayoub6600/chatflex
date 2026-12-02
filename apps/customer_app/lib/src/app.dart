import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';

import 'features/agents/agent_employee_screen.dart';
import 'features/chat/chat_screen.dart';
import 'features/invoice/invoice_quote_screen.dart';
import 'features/voice/voice_call_screen.dart';

final _router = GoRouter(
  routes: [
    GoRoute(path: '/', builder: (_, _) => const ChatScreen()),
    GoRoute(path: '/voice', builder: (_, _) => const VoiceCallScreen()),
    GoRoute(path: '/agents', builder: (_, _) => const AgentEmployeeScreen()),
    GoRoute(path: '/invoice', builder: (_, _) => const InvoiceQuoteScreen()),
  ],
);

class ChatFlexApp extends StatelessWidget {
  const ChatFlexApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp.router(
    title: 'ChatFlex',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar', 'LY'),
    supportedLocales: const [Locale('ar', 'LY'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ChatFlexTheme.light(),
    darkTheme: ChatFlexTheme.dark(),
    themeMode: ThemeMode.system,
    routerConfig: _router,
  );
}
