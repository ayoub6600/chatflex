import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'admin_api.dart';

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

  @override
  void initState() {
    super.initState();
    widget.api.onSessionLost = () {
      if (mounted) setState(() => _user = null);
    };
    _restore();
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
