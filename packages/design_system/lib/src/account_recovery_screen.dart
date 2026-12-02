import 'package:flutter/material.dart';
import 'package:shared_models/shared_models.dart';

import 'chatflex_mark.dart';
import 'language_settings.dart';

String accountIssueMessage(BuildContext context, AccountActionIssue issue) =>
    switch (issue) {
      AccountActionIssue.invalidInput => context.l10n.accountInvalidDetails,
      AccountActionIssue.unavailable => context.l10n.recoveryUnavailable,
      AccountActionIssue.invalidLink => context.l10n.recoveryInvalidLink,
      AccountActionIssue.rateLimited => context.l10n.recoveryRateLimited,
      AccountActionIssue.signedOut => context.l10n.recoverySignedOut,
      AccountActionIssue.network => context.l10n.accountNetworkError,
    };

class PasswordRecoveryScreen extends StatefulWidget {
  const PasswordRecoveryScreen({
    super.key,
    required this.requestLink,
    this.resetPassword,
    this.initialEmail = '',
    this.resetToken = '',
    this.isReset = false,
    this.onBack,
  });
  final Future<AccountActionIssue?> Function(String email, String locale)
  requestLink;
  final Future<AccountActionIssue?> Function(
    String email,
    String token,
    String password,
  )?
  resetPassword;
  final String initialEmail;
  final String resetToken;
  final bool isReset;
  final VoidCallback? onBack;

  @override
  State<PasswordRecoveryScreen> createState() => _PasswordRecoveryScreenState();
}

class _PasswordRecoveryScreenState extends State<PasswordRecoveryScreen> {
  final _form = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.initialEmail);
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  AccountActionIssue? _issue;
  bool _busy = false;
  bool _done = false;
  bool _showPassword = false;
  bool _submitted = false;

  bool get _badProof =>
      widget.isReset &&
      (widget.resetToken.isEmpty || !widget.initialEmail.contains('@'));

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _badProof) return;
    setState(() => _submitted = true);
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _issue = null;
    });
    AccountActionIssue? result;
    try {
      result = widget.isReset
          ? await widget.resetPassword!(
              _email.text.trim(),
              widget.resetToken,
              _password.text,
            )
          : await widget.requestLink(
              _email.text.trim(),
              Localizations.localeOf(context).languageCode,
            );
    } catch (_) {
      result = AccountActionIssue.network;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _issue = result;
      _done = result == null;
    });
    if (_done) {
      _password.clear();
      _confirmation.clear();
    }
  }

  @override
  Widget build(BuildContext context) => _AccountFormFrame(
    title: widget.isReset
        ? context.l10n.resetPasswordTitle
        : context.l10n.recoveryTitle,
    intro: widget.isReset
        ? context.l10n.resetPasswordIntro
        : context.l10n.recoveryIntro,
    busy: _busy,
    onBack: widget.onBack,
    children: [
      if (_badProof)
        _AccountStatus(text: context.l10n.recoveryInvalidLink, error: true)
      else if (_done)
        _AccountStatus(
          text: widget.isReset
              ? context.l10n.passwordResetDone
              : context.l10n.recoveryRequested,
        )
      else
        Form(
          key: _form,
          autovalidateMode: _submitted
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _email,
                enabled: !_busy,
                readOnly: widget.isReset,
                textDirection: TextDirection.ltr,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(
                  labelText: context.l10n.email,
                  prefixIcon: const Icon(Icons.alternate_email),
                ),
                validator: (value) =>
                    value == null || !value.contains('@') || value.length > 255
                    ? context.l10n.invalidEmail
                    : null,
              ),
              if (widget.isReset) ...[
                const SizedBox(height: 18),
                TextFormField(
                  controller: _password,
                  enabled: !_busy,
                  textDirection: TextDirection.ltr,
                  obscureText: !_showPassword,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: context.l10n.password,
                    helperText: context.l10n.passwordMinimum,
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? context.l10n.hidePassword
                          : context.l10n.showPassword,
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                      icon: Icon(
                        _showPassword
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  validator: (value) => value == null || value.length < 12
                      ? context.l10n.invalidPassword
                      : value.length > 255
                      ? context.l10n.passwordMaxLength
                      : null,
                ),
                const SizedBox(height: 18),
                TextFormField(
                  controller: _confirmation,
                  enabled: !_busy,
                  textDirection: TextDirection.ltr,
                  obscureText: !_showPassword,
                  autofillHints: const [AutofillHints.newPassword],
                  decoration: InputDecoration(
                    labelText: context.l10n.confirmPassword,
                  ),
                  validator: (value) =>
                      value == null || value.isEmpty || value != _password.text
                      ? context.l10n.passwordMismatch
                      : null,
                ),
              ],
              if (_issue != null)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: _AccountStatus(
                    text: accountIssueMessage(context, _issue!),
                    error: true,
                  ),
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(
                        widget.isReset
                            ? context.l10n.saveNewPassword
                            : context.l10n.sendRecoveryLink,
                      ),
              ),
            ],
          ),
        ),
      const SizedBox(height: 12),
      TextButton(
        onPressed: _busy
            ? null
            : widget.onBack ?? () => Navigator.of(context).maybePop(),
        child: Text(context.l10n.backToLogin),
      ),
    ],
  );
}

class EmailVerificationScreen extends StatefulWidget {
  const EmailVerificationScreen({super.key, required this.verify, this.onBack});
  final Future<AccountActionIssue?> Function() verify;
  final VoidCallback? onBack;
  @override
  State<EmailVerificationScreen> createState() =>
      _EmailVerificationScreenState();
}

class _EmailVerificationScreenState extends State<EmailVerificationScreen> {
  bool _busy = false;
  bool _done = false;
  AccountActionIssue? _issue;
  Future<void> _verify() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _issue = null;
    });
    AccountActionIssue? issue;
    try {
      issue = await widget.verify();
    } catch (_) {
      issue = AccountActionIssue.network;
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _issue = issue;
        _done = issue == null;
      });
    }
  }

  @override
  Widget build(BuildContext context) => _AccountFormFrame(
    title: context.l10n.verifyEmailTitle,
    intro: context.l10n.verifyEmailIntro,
    busy: _busy,
    onBack: widget.onBack,
    children: [
      if (_done)
        _AccountStatus(text: context.l10n.emailVerifiedDone)
      else ...[
        if (_issue != null)
          _AccountStatus(
            text: accountIssueMessage(context, _issue!),
            error: true,
          ),
        const SizedBox(height: 20),
        FilledButton.icon(
          onPressed: _busy ? null : _verify,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.mark_email_read_outlined),
          label: Text(context.l10n.verifyEmailAction),
        ),
      ],
      const SizedBox(height: 12),
      TextButton(
        onPressed: _busy
            ? null
            : widget.onBack ?? () => Navigator.of(context).maybePop(),
        child: Text(context.l10n.close),
      ),
    ],
  );
}

class _AccountStatus extends StatelessWidget {
  const _AccountStatus({required this.text, this.error = false});
  final String text;
  final bool error;
  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      text,
      style: TextStyle(
        height: 1.6,
        color: error ? Theme.of(context).colorScheme.error : null,
      ),
    ),
  );
}

class _AccountFormFrame extends StatelessWidget {
  const _AccountFormFrame({
    required this.title,
    required this.intro,
    required this.children,
    required this.busy,
    this.onBack,
  });
  final String title;
  final String intro;
  final List<Widget> children;
  final bool busy;
  final VoidCallback? onBack;
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('ChatFlex', textDirection: TextDirection.ltr),
        leading: onBack == null
            ? null
            : BackButton(onPressed: busy ? null : onBack),
        actions: const [LanguageMenu()],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: ListView(
            padding: const EdgeInsets.all(28),
            children: [
              const Align(
                alignment: AlignmentDirectional.centerStart,
                child: ChatFlexMark(size: 64),
              ),
              const SizedBox(height: 28),
              Text(
                title,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              Text(
                intro,
                style: TextStyle(
                  height: 1.6,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 28),
              ...children,
            ],
          ),
        ),
      ),
    ),
  );
}
