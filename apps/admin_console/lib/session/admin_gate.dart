import 'dart:async';

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'admin_api.dart';
import 'google_button.dart';

class AdminGate extends StatefulWidget {
  const AdminGate({super.key, required this.api, required this.dashboard});
  final AdminApi api;
  final Widget Function(Map<String, dynamic>, Future<void> Function())
  dashboard;

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _form = GlobalKey<FormState>();
  Map<String, dynamic>? _user;
  bool _checking = true;
  bool _busy = false;
  bool _submitted = false;
  String Function(ChatFlexLocalizations)? _error;
  bool _googleReady = false;
  StreamSubscription<GoogleSignInAuthenticationEvent>? _googleEvents;

  @override
  void initState() {
    super.initState();
    widget.api.onSessionLost = () {
      if (mounted) setState(() => _user = null);
    };
    _restore();
    _prepareGoogle();
  }

  Future<void> _prepareGoogle() async {
    if (!kIsWeb) return;
    final clientId = await widget.api.googleWebClientId();
    if (clientId == null) return;
    try {
      await GoogleSignIn.instance.initialize(clientId: clientId);
    } catch (_) {
      return;
    }
    _googleEvents = GoogleSignIn.instance.authenticationEvents.listen((event) {
      if (event is GoogleSignInAuthenticationEventSignIn) {
        final token = event.user.authentication.idToken;
        if (token != null) _loginWithGoogle(token);
      }
    }, onError: (_) {});
    if (mounted) setState(() => _googleReady = true);
  }

  Future<void> _loginWithGoogle(String idToken) async {
    if (_busy || _user != null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await widget.api.loginWithGoogle(idToken);
      if (mounted) setState(() => _user = user);
    } catch (_) {
      unawaited(GoogleSignIn.instance.signOut().catchError((_) {}));
      if (mounted) {
        setState(
          () => _error = (l10n) => l10n.localeName.startsWith('ar')
              ? 'حساب جوجل هذا ما عندهش صلاحية الإدارة. استعمل حساب جوجل اللي بنفس إيميل الأدمن.'
              : 'This Google account has no owner access. Use the Google account with the admin email.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    try {
      final user = await widget.api.currentUser();
      if (mounted) setState(() => _user = user);
    } catch (_) {
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _login() async {
    setState(() => _submitted = true);
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await widget.api.login(_email.text.trim(), _password.text);
      _password.clear();
      if (mounted) setState(() => _user = user);
    } catch (_) {
      if (mounted) {
        setState(() => _error = (l10n) => l10n.adminLoginError);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _logout() async {
    try {
      await widget.api.logout();
      if (_googleReady) {
        unawaited(GoogleSignIn.instance.signOut().catchError((_) {}));
      }
      if (mounted) setState(() => _user = null);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(context.l10n.sessionLogoutError)),
        );
      }
    }
  }

  @override
  void dispose() {
    widget.api.onSessionLost = null;
    _googleEvents?.cancel();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_user != null) return widget.dashboard(_user!, _logout);
    return Scaffold(
      appBar: AppBar(actions: const [LanguageMenu()]),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 440),
            child: Form(
              key: _form,
              autovalidateMode: _submitted
                  ? AutovalidateMode.always
                  : AutovalidateMode.disabled,
              child: ListView(
                shrinkWrap: true,
                padding: EdgeInsets.all(28),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ChatFlexMark(size: 64),
                  ),
                  SizedBox(height: 24),
                  Text(
                    context.l10n.ownerWorkspace,
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  SizedBox(height: 8),
                  Text(context.l10n.adminLoginIntro),
                  SizedBox(height: 24),
                  if (_googleReady) ...[
                    Center(
                      child: googleSignInButton(
                        locale: Localizations.localeOf(context).languageCode,
                        width: 384,
                      ),
                    ),
                    SizedBox(height: 20),
                    Row(
                      children: [
                        Expanded(child: Divider()),
                        Padding(
                          padding: EdgeInsets.symmetric(horizontal: 12),
                          child: Text(
                            Localizations.localeOf(context).languageCode == 'ar'
                                ? 'أو بالإيميل'
                                : 'or with email',
                          ),
                        ),
                        Expanded(child: Divider()),
                      ],
                    ),
                    SizedBox(height: 20),
                  ],
                  TextFormField(
                    controller: _email,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: [AutofillHints.username],
                    decoration: InputDecoration(labelText: context.l10n.email),
                    validator: (v) => v != null && v.contains('@')
                        ? null
                        : context.l10n.invalidEmail,
                  ),
                  SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    textDirection: TextDirection.ltr,
                    obscureText: true,
                    autofillHints: [AutofillHints.password],
                    decoration: InputDecoration(
                      labelText: context.l10n.password,
                    ),
                    validator: (v) => v == null || v.isEmpty
                        ? context.l10n.passwordRequired
                        : null,
                  ),
                  if (_error != null)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        _error!(context.l10n),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _login,
                    child: _busy
                        ? SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : Text(context.l10n.adminLogin),
                  ),
                  SizedBox(height: 16),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => PasswordRecoveryScreen(
                                requestLink: widget.api.forgotPassword,
                                initialEmail: _email.text.trim(),
                              ),
                            ),
                          ),
                    child: Text(context.l10n.forgotPassword),
                  ),
                  Text(
                    context.l10n.adminAccessHint,
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
