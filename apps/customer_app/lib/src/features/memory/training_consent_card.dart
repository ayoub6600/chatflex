import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

/// «ساعد ليبو يتعلّم من صوري»: off by default. Turning it on first explains what is kept and why;
/// turning it off deletes the pictures collected so far.
class TrainingConsentCard extends StatefulWidget {
  const TrainingConsentCard({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<TrainingConsentCard> createState() => _TrainingConsentCardState();
}

class _TrainingConsentCardState extends State<TrainingConsentCard> {
  Map<String, dynamic>? _state;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final state = await widget.api.trainingConsent();
      if (mounted) setState(() => _state = state);
    } catch (_) {
      // Without the server's answer the setting stays hidden, and nothing is collected.
    }
  }

  Future<void> _change(bool on) async {
    final l10n = context.l10n;
    if (on) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(l10n.trainConsentTitle),
          scrollable: true,
          content: Text(
            l10n.trainConsentAsk,
            style: const TextStyle(height: 1.6),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                MaterialLocalizations.of(dialogContext).cancelButtonLabel,
              ),
            ),
            FilledButton(
              key: const ValueKey('train-consent-agree'),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.trainConsentAgree),
            ),
          ],
        ),
      );
      if (agreed != true || !mounted) return;
    }
    setState(() => _saving = true);
    String? notice;
    try {
      final state = await widget.api.setTrainingConsent(on);
      if (!on) notice = l10n.trainConsentStopped;
      if (mounted) setState(() => _state = state);
    } catch (_) {
      notice = l10n.trainConsentError;
    }
    if (!mounted) return;
    setState(() => _saving = false);
    if (notice != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(notice)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    final on = state?['enabled'] == true;
    // Accounts we know are under 18 never see it, unless it is on and has to be turned off.
    if (state == null || (state['available'] != true && !on)) {
      return const SizedBox.shrink();
    }
    final l10n = context.l10n;
    return Card(
      child: SwitchListTile(
        key: const ValueKey('train-consent-toggle'),
        value: on,
        onChanged: _saving ? null : _change,
        secondary: const Text('🎨', style: TextStyle(fontSize: 26)),
        title: Text(
          l10n.trainConsentTitle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          on
              ? l10n.trainConsentOn((state['pictures'] as num?)?.toInt() ?? 0)
              : l10n.trainConsentHint,
        ),
      ),
    );
  }
}
