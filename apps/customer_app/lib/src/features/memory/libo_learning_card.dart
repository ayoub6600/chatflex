import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

/// «ساعد ليبو يتعلّم من صوري»: off by default. Turning it on asks for a clear
/// yes (what is kept, what never is, 18 or older); turning it off says that
/// every kept picture is deleted, and deletes them.
class LiboLearningCard extends StatefulWidget {
  const LiboLearningCard({super.key, required this.api});

  final ChatFlexApiClient api;

  @override
  State<LiboLearningCard> createState() => _LiboLearningCardState();
}

class _LiboLearningCardState extends State<LiboLearningCard> {
  Map<String, dynamic>? _state;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    widget.api
        .liboLearning()
        .then((state) {
          if (mounted) setState(() => _state = state);
        })
        .catchError((_) {});
  }

  bool get _enabled => _state?['enabled'] == true;

  Future<bool> _confirm({required bool turnOn}) async {
    final l10n = context.l10n;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: turnOn ? Text(l10n.liboLearnConfirmTitle) : null,
        content: SingleChildScrollView(
          child: Text(
            turnOn ? l10n.liboLearnConfirmBody : l10n.liboLearnOffConfirm,
            style: const TextStyle(height: 1.6),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          FilledButton(
            key: ValueKey(turnOn ? 'libo-learn-agree' : 'libo-learn-off'),
            style: turnOn
                ? null
                : FilledButton.styleFrom(
                    backgroundColor: Theme.of(dialogContext).colorScheme.error,
                  ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(turnOn ? l10n.liboLearnAgree : l10n.liboLearnOffButton),
          ),
        ],
      ),
    );
    return sure == true;
  }

  Future<void> _change(bool on) async {
    final l10n = context.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (!await _confirm(turnOn: on) || !mounted) return;
    setState(() => _saving = true);
    try {
      final state = await widget.api.setLiboLearning(on);
      if (mounted) setState(() => _state = state);
    } on DioException catch (error) {
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            error.response?.statusCode == 403
                ? l10n.liboLearnNotAllowed
                : l10n.liboLearnError,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = _state;
    if (state == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    return Card(
      child: SwitchListTile(
        key: const ValueKey('libo-learn-toggle'),
        value: _enabled,
        onChanged: _saving ? null : _change,
        secondary: const Text('🎨', style: TextStyle(fontSize: 26)),
        title: Text(
          l10n.liboLearnToggle,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          _enabled
              ? l10n.liboLearnOn((state['pictures'] as num?)?.toInt() ?? 0)
              : l10n.liboLearnHint,
        ),
      ),
    );
  }
}
