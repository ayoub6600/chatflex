import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Links the shop's own number: number and name first, then Meta's code.
/// Pops `true` once the number is active.
///
/// With [coexist], a number already in the WhatsApp Business app can be
/// linked through Meta's own page instead and keeps working in both.
class WhatsAppLinkPage extends StatefulWidget {
  const WhatsAppLinkPage({
    super.key,
    required this.api,
    this.pending = false,
    this.coexist = false,
  });

  final ChatFlexApiClient api;

  /// A number was already added: go straight to the code.
  final bool pending;

  /// Meta's Embedded Signup for WhatsApp Business app numbers is available.
  final bool coexist;

  @override
  State<WhatsAppLinkPage> createState() => _WhatsAppLinkPageState();
}

class _WhatsAppLinkPageState extends State<WhatsAppLinkPage> {
  final _cc = TextEditingController(text: '218');
  final _number = TextEditingController();
  final _name = TextEditingController();
  final _code = TextEditingController();
  late bool _codeStep = widget.pending;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_cc, _number, _name, _code]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(Future<void> Function() work) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work();
    } catch (e) {
      if (mounted) {
        setState(
          () => _error =
              ChatFlexApiClient.errorMessage(e) ?? context.l10n.waError,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _sendCode(String method) => _run(() async {
    await widget.api.whatsappAddNumber(
      cc: _cc.text.trim(),
      number: _number.text
          .replaceAll(RegExp(r'\D'), '')
          .replaceFirst(RegExp('^0'), ''),
      name: _name.text.trim(),
      method: method,
    );
    if (mounted) setState(() => _codeStep = true);
  });

  /// Opens Meta's signup page in the browser; the plugins page reloads the
  /// link state when the app comes back.
  Future<void> _linkBusinessApp() => _run(() async {
    final link = await widget.api.startLink('whatsapp');
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.waCoexistHint)));
    await launchUrl(Uri.parse(link.url), mode: LaunchMode.externalApplication);
    if (mounted) Navigator.of(context).pop(false);
  });

  Future<void> _activate() => _run(() async {
    await widget.api.whatsappVerifyNumber(_code.text.trim());
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(context.l10n.waLinked)));
    Navigator.of(context).pop(true);
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      key: const ValueKey('whatsapp-link-page'),
      appBar: AppBar(title: Text(l10n.waLinkTitle)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (widget.coexist && !_codeStep) ...[
            Card(
              key: const ValueKey('wa-coexist'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      l10n.waCoexistTitle,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    const SizedBox(height: 8),
                    Text(l10n.waCoexistDetail),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      key: const ValueKey('wa-coexist-link'),
                      onPressed: _busy ? null : _linkBusinessApp,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: Text(l10n.waCoexistButton),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              l10n.waNewNumberTitle,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
          ],
          Text(l10n.waLinkIntro),
          const SizedBox(height: 16),
          if (!_codeStep) ...[
            Row(
              children: [
                SizedBox(
                  width: 90,
                  child: TextField(
                    controller: _cc,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: l10n.waCountryCode,
                      prefixText: '+',
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: const ValueKey('wa-number'),
                    controller: _number,
                    keyboardType: TextInputType.phone,
                    decoration: InputDecoration(labelText: l10n.waNumber),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('wa-name'),
              controller: _name,
              decoration: InputDecoration(labelText: l10n.waBusinessName),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('wa-send-sms'),
              onPressed: _busy ? null : () => _sendCode('SMS'),
              child: Text(l10n.waBySms),
            ),
            TextButton(
              onPressed: _busy ? null : () => _sendCode('VOICE'),
              child: Text(l10n.waByCall),
            ),
          ] else ...[
            TextField(
              key: const ValueKey('wa-code'),
              controller: _code,
              keyboardType: TextInputType.number,
              maxLength: 6,
              decoration: InputDecoration(labelText: l10n.waCode),
            ),
            FilledButton(
              key: const ValueKey('wa-activate'),
              onPressed: _busy ? null : _activate,
              child: Text(l10n.waActivate),
            ),
          ],
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Center(child: CircularProgressIndicator()),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
        ],
      ),
    );
  }
}
