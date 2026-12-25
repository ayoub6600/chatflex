import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'training_consent_card.dart';

/// «ذاكرتي»: the customer turns long memory on or off and sees, edits or
/// deletes everything the octopus knows about them.
class MemoryPage extends StatefulWidget {
  const MemoryPage({super.key, required this.api, this.onChanged});

  final ChatFlexApiClient api;

  /// Called with the fresh state after every change (on/off, opener).
  final ValueChanged<Map<String, dynamic>>? onChanged;

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage> {
  Map<String, dynamic>? _state;
  bool _failed = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _run(widget.api.memory);
  }

  bool get _enabled => _state?['enabled'] == true;

  List<Map<String, dynamic>> get _items =>
      ((_state?['items'] as List?) ?? const [])
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .toList();

  Future<void> _run(Future<Map<String, dynamic>> Function() action) async {
    setState(() => _saving = true);
    try {
      final state = await action();
      if (!mounted) return;
      setState(() {
        _state = state;
        _failed = false;
      });
      widget.onChanged?.call(state);
    } catch (_) {
      if (!mounted) return;
      if (_state == null) {
        setState(() => _failed = true);
      } else {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(context.l10n.memoryLoadError)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _write({Map<String, dynamic>? item}) async {
    final text = await showDialog<String>(
      context: context,
      builder: (_) => _MemoryDialog(initial: item?['content'] as String?),
    );
    if (text == null || text.trim().length < 2) return;
    final id = item?['id'];
    await _run(
      () => id is int
          ? widget.api.editMemory(id, text.trim())
          : widget.api.addMemory(text.trim()),
    );
  }

  Future<void> _clear() async {
    final l10n = context.l10n;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        content: Text(l10n.memoryClearConfirm.called),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              MaterialLocalizations.of(dialogContext).cancelButtonLabel,
            ),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.memoryClear),
          ),
        ],
      ),
    );
    if (sure == true) await _run(widget.api.clearMemory);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final items = _items;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.memoryTitle),
        actions: [
          if (items.isNotEmpty)
            IconButton(
              tooltip: l10n.memoryClear,
              onPressed: _saving ? null : _clear,
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
        ],
      ),
      floatingActionButton: _state == null
          ? null
          : FloatingActionButton.extended(
              key: const ValueKey('memory-add'),
              onPressed: _saving ? null : _write,
              icon: const Icon(Icons.add_rounded),
              label: Text(l10n.memoryAdd),
            ),
      body: _state == null
          ? Center(
              child: _failed
                  ? Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        l10n.memoryLoadError,
                        textAlign: TextAlign.center,
                      ),
                    )
                  : const CircularProgressIndicator(),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                const Center(
                  child: OctopusCharacter(mood: OctopusMood.idle, size: 92),
                ),
                const SizedBox(height: 12),
                Text(
                  l10n.memoryIntro.called,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: scheme.onSurfaceVariant, height: 1.6),
                ),
                const SizedBox(height: 12),
                Card(
                  child: SwitchListTile(
                    key: const ValueKey('memory-toggle'),
                    value: _enabled,
                    onChanged: _saving
                        ? null
                        : (on) => _run(() => widget.api.setMemoryEnabled(on)),
                    secondary: const Text('🧠', style: TextStyle(fontSize: 26)),
                    title: Text(
                      l10n.memoryToggle.called,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(l10n.memoryToggleHint),
                  ),
                ),
                if (!_enabled)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
                    child: Text(
                      l10n.memoryOff,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                const SizedBox(height: 8),
                TrainingConsentCard(api: widget.api),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.memoryTitle,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      l10n.memoryCount(
                        items.length,
                        (_state?['max_items'] as num?)?.toInt() ?? 80,
                      ),
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (items.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      l10n.memoryEmpty,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                for (final item in items.reversed)
                  Card(
                    child: ListTile(
                      key: ValueKey('memory-${item['id']}'),
                      title: Text('${item['content']}'),
                      subtitle: item['remind_at'] is String
                          // «ذاكرة الحياة»: a reminder the octopus set by itself.
                          ? Text(
                              item['repeat'] == 'yearly'
                                  ? l10n.memoryRemindYearly(
                                      item['remind_at'] as String,
                                    )
                                  : l10n.memoryRemindAt(
                                      item['remind_at'] as String,
                                    ),
                              key: ValueKey('memory-remind-${item['id']}'),
                              style: const TextStyle(
                                color: ChatFlexColors.orange,
                              ),
                            )
                          : item['follow_up'] is String
                          ? Text(
                              l10n.memoryWillAsk(item['follow_up'] as String),
                              style: const TextStyle(
                                color: ChatFlexColors.orange,
                              ),
                            )
                          : null,
                      onTap: _saving ? null : () => _write(item: item),
                      trailing: IconButton(
                        tooltip: l10n.memoryDelete,
                        onPressed: _saving || item['id'] is! int
                            ? null
                            : () => _run(
                                () =>
                                    widget.api.deleteMemory(item['id'] as int),
                              ),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _MemoryDialog extends StatefulWidget {
  const _MemoryDialog({this.initial});

  final String? initial;

  @override
  State<_MemoryDialog> createState() => _MemoryDialogState();
}

class _MemoryDialogState extends State<_MemoryDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final material = MaterialLocalizations.of(context);
    return AlertDialog(
      title: Text(widget.initial == null ? l10n.memoryAdd : l10n.memoryEdit),
      content: TextField(
        controller: _text,
        autofocus: true,
        maxLength: 300,
        minLines: 1,
        maxLines: 4,
        decoration: InputDecoration(hintText: l10n.memoryAddHint),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(material.cancelButtonLabel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _text.text),
          child: Text(material.saveButtonLabel),
        ),
      ],
    );
  }
}
