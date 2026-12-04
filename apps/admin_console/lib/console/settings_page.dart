import 'package:flutter/material.dart';

import 'console_api.dart';
import 'widgets.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.api,
    required this.userName,
    this.onNameChanged,
  });
  final ConsoleApi api;
  final String userName;
  final ValueChanged<String>? onNameChanged;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  late Future<Json> _data = widget.api.system();
  late String _name = widget.userName;

  void _reload() => setState(() {
    _data = widget.api.system();
  });

  Future<void> _editName() async {
    final tx = context.tx;
    final name = await askText(
      context,
      title: tx.editName,
      label: tx.name,
      initial: _name,
      maxLength: 120,
      action: tx.save,
    );
    if (name == null || !mounted) return;
    if (await runAction(context, () => widget.api.updateProfile(name))) {
      setState(() => _name = name);
      widget.onNameChanged?.call(name);
    }
  }

  Future<void> _changePassword() async {
    final result = await showDialog<(String, String)>(
      context: context,
      builder: (_) => const _PasswordDialog(),
    );
    if (result == null || !mounted) return;
    await runAction(
      context,
      () => widget.api.changePassword(current: result.$1, password: result.$2),
      success: context.tx.passwordChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return ConsolePage(
      title: tx.settingsTitle,
      actions: [
        OutlinedButton.icon(
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
          label: Text(tx.refresh),
        ),
      ],
      children: [
        Loader<Json>(
          future: _data,
          onRetry: _reload,
          builder: (context, data) {
            final me = (data['admins'] as List).cast<Map>();
            final keys = (data['keys'] as Map?) ?? const {};
            final features = (data['features'] as Map?) ?? const {};
            final fallbacks = ((data['ai_fallbacks'] as List?) ?? const [])
                .cast<String>();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionCard(
                  title: tx.account,
                  child: Column(
                    children: [
                      InfoRow(
                        tx.name,
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: _editName,
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: Text(tx.editName),
                            ),
                          ],
                        ),
                      ),
                      InfoRow(
                        tx.changePassword,
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: OutlinedButton.icon(
                            onPressed: _changePassword,
                            icon: const Icon(Icons.password),
                            label: Text(tx.changePassword),
                          ),
                        ),
                      ),
                      InfoRow(tx.language, Text(tx.languageHint)),
                    ],
                  ),
                ),
                SectionCard(
                  title: tx.systemStatus,
                  child: Column(
                    children: [
                      InfoRow(tx.environment, Text('${data['environment']}')),
                      InfoRow(tx.release, Text('${data['release'] ?? '—'}')),
                      InfoRow(
                        tx.database,
                        _state(
                          data['database'] == true,
                          tx.working,
                          tx.notWorking,
                        ),
                      ),
                      InfoRow(
                        tx.mail,
                        _state(
                          data['mail_ready'] == true,
                          tx.working,
                          tx.notWorking,
                        ),
                      ),
                      InfoRow(
                        tx.plansEnforced,
                        _state(data['plans_enforced'] == true, tx.yes, tx.no),
                      ),
                      InfoRow(
                        tx.activeProvider,
                        Text(
                          tx.providerName(data['ai_provider'] as String?),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      InfoRow(
                        tx.fallbacks,
                        Text(
                          fallbacks.isEmpty
                              ? tx.none
                              : fallbacks.map(tx.providerName).join('، '),
                        ),
                      ),
                      InfoRow(
                        tx.serverKeys,
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final entry in keys.entries)
                              Pill(
                                '${tx.providerName('${entry.key}' == 'openrouter' ? 'openrouter_free' : '${entry.key}')}: ${entry.value == true ? tx.configured : tx.missing}',
                                tone: entry.value == true
                                    ? PillTone.good
                                    : PillTone.neutral,
                              ),
                          ],
                        ),
                      ),
                      InfoRow(
                        tx.features,
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final entry in features.entries)
                              Pill(
                                '${tx.featureName('${entry.key}')}: ${entry.value == true ? tx.yes : tx.no}',
                                tone: entry.value == true
                                    ? PillTone.good
                                    : PillTone.neutral,
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        tx.serverSettingsHint,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                SectionCard(
                  title: tx.admins,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final admin in me)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: InitialAvatar('${admin['name']}'),
                          title: Text('${admin['name']}'),
                          subtitle: Text('${admin['email']}'),
                          trailing: Pill(tx.admin, tone: PillTone.brand),
                        ),
                      const SizedBox(height: 6),
                      Text(
                        tx.adminsHint,
                        style: TextStyle(
                          fontSize: 12,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _state(bool ok, String good, String bad) => Align(
    alignment: AlignmentDirectional.centerStart,
    child: Pill(
      ok ? good : bad,
      tone: ok ? PillTone.good : PillTone.warn,
      icon: ok ? Icons.check_circle : Icons.info_outline,
    ),
  );
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _password = TextEditingController();
  final _repeat = TextEditingController();

  @override
  void dispose() {
    _current.dispose();
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tx = context.tx;
    return AlertDialog(
      title: Text(tx.changePassword),
      content: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 320, maxWidth: 420),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _current,
                obscureText: true,
                autofillHints: const [AutofillHints.password],
                decoration: InputDecoration(labelText: tx.currentPassword),
                validator: (v) => (v ?? '').isEmpty ? tx.reasonRequired : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _password,
                obscureText: true,
                autofillHints: const [AutofillHints.newPassword],
                decoration: InputDecoration(labelText: tx.newPassword),
                validator: (v) =>
                    (v ?? '').length < 12 ? tx.passwordShort : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _repeat,
                obscureText: true,
                decoration: InputDecoration(labelText: tx.repeatPassword),
                validator: (v) =>
                    v != _password.text ? tx.passwordsDiffer : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tx.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (_form.currentState!.validate())
              Navigator.pop(context, (_current.text, _password.text));
          },
          child: Text(tx.save),
        ),
      ],
    );
  }
}
