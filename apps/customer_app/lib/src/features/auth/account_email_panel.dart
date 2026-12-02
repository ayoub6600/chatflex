import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

class AccountEmailPanel extends StatefulWidget {
  const AccountEmailPanel({
    super.key,
    required this.api,
    required this.user,
    required this.onUpdated,
  });
  final ChatFlexApiClient api;
  final Map<String, dynamic> user;
  final ValueChanged<Map<String, dynamic>> onUpdated;
  @override
  State<AccountEmailPanel> createState() => _AccountEmailPanelState();
}

class _AccountEmailPanelState extends State<AccountEmailPanel> {
  late Map<String, dynamic> _user = widget.user;
  bool _busy = false;
  bool _requested = false;
  AccountActionIssue? _issue;

  Future<void> _resend() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _issue = null;
      _requested = false;
    });
    final issue = await widget.api.resendVerification(
      Localizations.localeOf(context).languageCode,
    );
    if (mounted) {
      setState(() {
        _busy = false;
        _issue = issue;
        _requested = issue == null;
      });
    }
  }

  Future<void> _refresh() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _issue = null;
      _requested = false;
    });
    try {
      final user = await widget.api.currentUser();
      if (!mounted) return;
      setState(() => _user = user);
      widget.onUpdated(user);
    } catch (error) {
      if (mounted) {
        setState(
          () => _issue =
              error is DioException && error.response?.statusCode == 401
              ? AccountActionIssue.signedOut
              : AccountActionIssue.network,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final verified = _user['email_verified_at'] != null;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n.yourAccount,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 12),
          Text(_user['name'] as String),
          const SizedBox(height: 4),
          Text(_user['email'] as String, textDirection: TextDirection.ltr),
          const SizedBox(height: 16),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              verified
                  ? Icons.verified_outlined
                  : Icons.mark_email_unread_outlined,
            ),
            title: Text(
              verified
                  ? context.l10n.emailVerified
                  : context.l10n.emailUnverified,
            ),
          ),
          if (_busy) const LinearProgressIndicator(),
          if (_requested)
            Semantics(
              liveRegion: true,
              child: Text(context.l10n.verificationRequested),
            ),
          if (_issue != null)
            Semantics(
              liveRegion: true,
              child: Text(
                accountIssueMessage(context, _issue!),
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (!verified)
            FilledButton.tonalIcon(
              onPressed: _busy ? null : _resend,
              icon: const Icon(Icons.outgoing_mail),
              label: Text(context.l10n.sendVerification),
            ),
          TextButton.icon(
            onPressed: _busy ? null : _refresh,
            icon: const Icon(Icons.refresh),
            label: Text(context.l10n.refreshAccount),
          ),
        ],
      ),
    );
  }
}
