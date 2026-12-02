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
  String? _error;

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
        setState(
          () => _error =
              'تعذّر الدخول. تحقق من البيانات وصلاحية الحساب والاتصال.',
        );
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
          const SnackBar(
            content: Text('تعذّر إلغاء الجلسة. تحقق من الاتصال وحاول مجددًا.'),
          ),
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
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (_user != null) return widget.dashboard(_user!, _logout);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _form,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(28),
                children: [
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: ChatFlexMark(size: 64),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'مساحة المالك',
                    style: Theme.of(context).textTheme.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  const Text('سجّل بحساب مفعّل للإدارة لمتابعة ChatFlex.'),
                  const SizedBox(height: 24),
                  TextFormField(
                    controller: _email,
                    textDirection: TextDirection.ltr,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.username],
                    decoration: const InputDecoration(
                      labelText: 'البريد الإلكتروني',
                    ),
                    validator: (v) => v != null && v.contains('@')
                        ? null
                        : 'اكتب بريدًا صحيحًا',
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _password,
                    textDirection: TextDirection.ltr,
                    obscureText: true,
                    autofillHints: const [AutofillHints.password],
                    decoration: const InputDecoration(labelText: 'كلمة المرور'),
                    validator: (v) =>
                        v == null || v.isEmpty ? 'اكتب كلمة المرور' : null,
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  const SizedBox(height: 24),
                  FilledButton(
                    onPressed: _busy ? null : _login,
                    child: _busy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('دخول الإدارة'),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'صلاحية الإدارة تُفعّل من السيرفر لحساب موجود.',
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
