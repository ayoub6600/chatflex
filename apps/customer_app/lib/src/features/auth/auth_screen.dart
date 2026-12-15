import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import 'google_web_button.dart';
import 'social_sign_in.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({
    super.key,
    required this.api,
    this.socialSignIn,
    this.register = false,
  });
  final ChatFlexApiClient api;

  /// Opens on «create account» instead of «sign in».
  final bool register;

  /// Replaced in tests; defaults to the real Google/Apple flows.
  final SocialSignIn? socialSignIn;

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  late bool _register = widget.register;
  bool _busy = false;
  bool _showPassword = false;
  bool _submitted = false;
  String Function(ChatFlexLocalizations)? _error;
  late final SocialSignIn _social =
      widget.socialSignIn ?? SocialSignIn(widget.api);
  SocialSignInOptions _socialOptions = SocialSignInOptions.none;
  bool _googleWebReady = false;
  StreamSubscription<SocialCredential>? _googleWebEvents;

  @override
  void initState() {
    super.initState();
    unawaited(_loadSocialOptions());
  }

  Future<void> _loadSocialOptions() async {
    final options = await _social.load();
    if (!mounted) return;
    setState(() => _socialOptions = options);
    if (kIsWeb && options.google) {
      try {
        await _social.prepareGoogle(options);
        _googleWebEvents = _social.googleWebCredentials.listen(
          (credential) => _continueWith(() async => credential),
          onError: (Object _) {
            if (mounted) {
              setState(() => _error = (l10n) => l10n.socialSignInError);
            }
          },
        );
        if (mounted) setState(() => _googleWebReady = true);
      } catch (_) {
        // Leave the Google button hidden; email and Apple still work.
      }
    }
  }

  Future<void> _continueWith(
    Future<SocialCredential?> Function() providerFlow,
  ) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final credential = await providerFlow();
      if (credential == null) return;
      final result = await _social.exchange(credential);
      if (mounted) Navigator.of(context).pop(result);
    } on SocialSignInFailure catch (failure) {
      if (mounted) {
        setState(
          () => _error = switch (failure.code) {
            'email_required' => (l10n) => l10n.socialEmailRequired,
            'provider_not_configured' ||
            'provider_unavailable' => (l10n) => l10n.socialUnavailable,
            _ => (l10n) => l10n.socialSignInError,
          },
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = (l10n) => l10n.socialSignInError);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    unawaited(_googleWebEvents?.cancel());
    _name.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _submitted = true);
    if (!_form.currentState!.validate()) return;
    if (!widget.api.secureAuthenticationTransport) {
      setState(() => _error = (l10n) => l10n.httpsRequired);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await widget.api.authenticate(
        email: _email.text.trim(),
        password: _password.text,
        deviceName: 'ChatFlex mobile',
        name: _register ? _name.text.trim() : null,
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      // On the computer, say why (no network, certificate…) so it can be fixed.
      final why =
          defaultTargetPlatform == TargetPlatform.windows &&
              !(e is DioException && e.response != null)
          ? '\n(${e is DioException ? (e.error ?? e.type) : e})'
          : '';
      if (mounted) {
        setState(() => _error = (l10n) => '${l10n.loginError}$why');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      actions: const [LanguageMenu()],
      title: Text(
        'ChatFlex',
        textDirection: TextDirection.ltr,
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
      ),
    ),
    body: Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 440),
        child: Form(
          key: _form,
          autovalidateMode: _submitted
              ? AutovalidateMode.always
              : AutovalidateMode.disabled,
          child: ListView(
            padding: EdgeInsets.fromLTRB(24, 20, 24, 32),
            children: [
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(25),
                    boxShadow: [
                      BoxShadow(
                        color: ChatFlexColors.orange.withValues(alpha: .14),
                        blurRadius: 30,
                        offset: Offset(0, 10),
                      ),
                    ],
                  ),
                  child: ChatFlexMark(size: 64),
                ),
              ),
              SizedBox(height: 25),
              Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ChatFlexColors.orange,
                    ),
                  ),
                  SizedBox(width: 8),
                  Text(
                    _register
                        ? context.l10n.firstStep
                        : context.l10n.yourSpaceAwaits,
                    style: TextStyle(
                      color: ChatFlexColors.orangeStrong,
                      fontWeight: FontWeight.w700,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 10),
              Text(
                _register
                    ? context.l10n.welcomeChatFlex
                    : context.l10n.welcomeBack,
                style: Theme.of(context).textTheme.headlineSmall
                    ?.copyWith(fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 8),
              Text(
                _register
                    ? context.l10n.registerIntro
                    : context.l10n.loginIntro,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                  height: 1.6,
                ),
              ),
              SizedBox(height: 30),
              if (_register) ...[
                TextFormField(
                  controller: _name,
                  decoration: InputDecoration(
                    labelText: context.l10n.name,
                    prefixIcon: Icon(Icons.person_outline_rounded),
                  ),
                  autofillHints: [AutofillHints.name],
                  validator: (v) => v == null || v.trim().isEmpty
                      ? context.l10n.nameRequired
                      : null,
                ),
                SizedBox(height: 14),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: [AutofillHints.email],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: context.l10n.email,
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
                validator: (v) => v == null || !v.contains('@')
                    ? context.l10n.invalidEmail
                    : null,
              ),
              SizedBox(height: 14),
              TextFormField(
                controller: _password,
                obscureText: !_showPassword,
                autofillHints: [
                  if (_register)
                    AutofillHints.newPassword
                  else
                    AutofillHints.password,
                ],
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: context.l10n.password,
                  helperText: _register ? context.l10n.passwordMinimum : null,
                  prefixIcon: Icon(Icons.lock_outline_rounded),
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
                validator: (v) =>
                    v == null || v.isEmpty || (_register && v.length < 12)
                    ? context.l10n.invalidPassword
                    : null,
              ),
              if (_error != null)
                Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Text(
                    _error!(context.l10n),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              SizedBox(height: 20),
              if (!_register)
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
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
                ),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : Text(
                        _register
                            ? context.l10n.createAccount
                            : context.l10n.login,
                      ),
              ),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                        _register = !_register;
                        _submitted = false;
                        _error = null;
                      }),
                child: Text(
                  _register
                      ? context.l10n.alreadyHaveAccount
                      : context.l10n.newAccount,
                ),
              ),
              if (_socialOptions.any) ...[
                SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: Divider()),
                    Flexible(
                      flex: 4,
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Text(
                          context.l10n.otherMethods,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    Expanded(child: Divider()),
                  ],
                ),
                SizedBox(height: 12),
                if (_socialOptions.apple) ...[
                  SizedBox(
                    height: 48,
                    child: SignInWithAppleButton(
                      text: context.l10n.continueWithApple,
                      height: 48,
                      borderRadius: BorderRadius.circular(24),
                      style: Theme.of(context).brightness == Brightness.dark
                          ? SignInWithAppleButtonStyle.white
                          : SignInWithAppleButtonStyle.black,
                      onPressed: () {
                        if (!_busy) {
                          unawaited(
                            _continueWith(() => _social.apple(_socialOptions)),
                          );
                        }
                      },
                    ),
                  ),
                  SizedBox(height: 10),
                ],
                if (_socialOptions.google && kIsWeb && _googleWebReady)
                  Center(
                    child: LayoutBuilder(
                      builder: (context, constraints) => googleWebButton(
                        locale: Localizations.localeOf(context).languageCode,
                        width: constraints.maxWidth,
                      ),
                    ),
                  )
                else if (_socialOptions.google && !kIsWeb)
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _continueWith(
                            () => _social.google(_socialOptions),
                          ),
                    icon: Text(
                      'G',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                        color: Color(0xFF4285F4),
                      ),
                    ),
                    label: Text(context.l10n.continueWithGoogle),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}
