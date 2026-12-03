import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_models/shared_models.dart';

import 'admin_api.dart';

enum _SettingsIssue { load, save, invalid, conflict }

class AiSettingsPanel extends StatefulWidget {
  const AiSettingsPanel({super.key, required this.api, this.onSaved});
  final AdminApi api;
  final VoidCallback? onSaved;
  @override
  State<AiSettingsPanel> createState() => _AiSettingsPanelState();
}

class _AiSettingsPanelState extends State<AiSettingsPanel> {
  var _form = GlobalKey<FormState>();
  final _model = TextEditingController();
  final _output = TextEditingController();
  final _platform = TextEditingController();
  final _account = TextEditingController();
  AiRuntimeSettings? _settings;
  String _provider = 'mock';
  bool _loading = true;
  bool _saving = false;
  bool _confirming = false;
  bool get _locked => _saving || _confirming;
  bool _submitted = false;
  bool _saved = false;
  _SettingsIssue? _issue;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _populate(AiRuntimeSettings settings) {
    _settings = settings;
    _provider = const {
      'openrouter_free',
      'deepseek',
    }.contains(settings.provider)
        ? settings.provider
        : 'mock';
    _model.text = settings.freeModel;
    _output.text = '${settings.maxOutputTokens}';
    _platform.text = '${settings.platformDailyLimit}';
    _account.text = '${settings.accountDailyLimit}';
    _form = GlobalKey<FormState>();
    _submitted = false;
  }

  Future<void> _load() async {
    if (_locked) return;
    setState(() {
      _loading = true;
      _issue = null;
      _saved = false;
    });
    try {
      final settings = await widget.api.aiSettings();
      if (mounted) setState(() => _populate(settings));
    } catch (_) {
      if (mounted) setState(() => _issue = _SettingsIssue.load);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  int? _integer(String text) => int.tryParse(
    text.replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
      final unit = match[0]!.codeUnitAt(0);
      return '${unit >= 0x6f0 ? unit - 0x6f0 : unit - 0x660}';
    }),
  );

  String _providerName(String provider) => switch (provider) {
    'mock' => context.l10n.mockProvider,
    'openrouter_free' => context.l10n.freeProvider,
    'deepseek' => context.l10n.deepseekProvider,
    _ => provider,
  };

  Future<void> _save() async {
    if (_locked ||
        _loading ||
        _settings == null ||
        _issue == _SettingsIssue.conflict) {
      return;
    }
    setState(() => _submitted = true);
    if (!_form.currentState!.validate()) return;
    final payload = <String, dynamic>{
      'revision': _settings!.revision,
      'provider': _provider,
      'free_model': _model.text.trim(),
      'max_output_tokens': _integer(_output.text)!,
      'platform_daily_limit': _integer(_platform.text)!,
      'account_daily_limit': _integer(_account.text)!,
    };
    setState(() {
      _confirming = true;
      _issue = null;
      _saved = false;
    });
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.confirmAiSettings),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.aiSettingsSummary(
                  _providerName(_provider),
                  payload['free_model'] as String,
                  payload['platform_daily_limit'] as int,
                  payload['account_daily_limit'] as int,
                ),
              ),
              if (_provider != 'mock') ...[
                const SizedBox(height: 16),
                Text(context.l10n.liveDataNotice),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.l10n.applySettings),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true) {
      setState(() => _confirming = false);
      return;
    }
    setState(() {
      _confirming = false;
      _saving = true;
    });
    try {
      final settings = await widget.api.updateAiSettings(payload);
      if (!mounted) return;
      setState(() {
        _populate(settings);
        _saved = true;
      });
      widget.onSaved?.call();
    } catch (error) {
      if (mounted) {
        setState(
          () => _issue = switch (error is DioException
              ? error.response?.statusCode
              : null) {
            409 => _SettingsIssue.conflict,
            422 => _SettingsIssue.invalid,
            _ => _SettingsIssue.save,
          },
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    _model.dispose();
    _output.dispose();
    _platform.dispose();
    _account.dispose();
    super.dispose();
  }

  Widget _number(
    TextEditingController controller,
    String label,
    String id,
    int max,
  ) => TextFormField(
    key: ValueKey(id),
    controller: controller,
    enabled: !_locked,
    keyboardType: TextInputType.number,
    textDirection: TextDirection.ltr,
    inputFormatters: [
      FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩۰-۹]')),
    ],
    decoration: InputDecoration(labelText: label),
    validator: (text) {
      final value = _integer(text ?? '');
      if (value == null || value < 1 || value > max) {
        return context.l10n.integerRange(1, max);
      }
      if (id == 'account-limit' && value > (_integer(_platform.text) ?? 0)) {
        return context.l10n.accountLimitTooHigh;
      }
      return null;
    },
  );

  Widget _status(bool ready, String label) => ListTile(
    contentPadding: EdgeInsets.zero,
    dense: true,
    leading: Icon(
      ready ? Icons.check_circle_outline : Icons.hourglass_empty,
      color: ready
          ? Theme.of(context).colorScheme.primary
          : Theme.of(context).colorScheme.onSurfaceVariant,
    ),
    title: Text(label),
  );

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            context.l10n.aiControls,
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          Text(context.l10n.aiControlsIntro),
          const SizedBox(height: 16),
          if (_loading) const LinearProgressIndicator(),
          if (_issue != null)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Semantics(
                liveRegion: true,
                child: Text(
                  switch (_issue!) {
                    _SettingsIssue.load => context.l10n.aiSettingsLoadError,
                    _SettingsIssue.save => context.l10n.aiSettingsSaveError,
                    _SettingsIssue.invalid => context.l10n.aiSettingsInvalid,
                    _SettingsIssue.conflict => context.l10n.aiSettingsConflict,
                  },
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            ),
          if (_saved)
            Semantics(
              liveRegion: true,
              child: Text(context.l10n.aiSettingsSaved),
            ),
          if (!_loading && _settings != null) ...[
            Text(
              context.l10n.activeAiProvider(_providerName(_settings!.provider)),
            ),
            _status(
              _settings!.freeKeyConfigured,
              _settings!.freeKeyConfigured
                  ? context.l10n.freeKeyReady
                  : context.l10n.freeKeyMissing,
            ),
            _status(
              _settings!.deepseekKeyConfigured,
              _settings!.deepseekKeyConfigured
                  ? context.l10n.deepseekKeyReady
                  : context.l10n.deepseekKeyMissing,
            ),
            _status(
              _settings!.liveActivationAllowed,
              _settings!.liveActivationAllowed
                  ? context.l10n.activationAllowed
                  : context.l10n.activationBlocked,
            ),
            _status(
              _settings!.mailReady,
              _settings!.mailReady
                  ? context.l10n.mailReady
                  : context.l10n.mailMissing,
            ),
            Text(
              context.l10n.keyPresenceNote,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (!_settings!.storageReady) Text(context.l10n.aiStorageMissing),
            Form(
              key: _form,
              autovalidateMode: _submitted
                  ? AutovalidateMode.always
                  : AutovalidateMode.disabled,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _provider,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.l10n.providerLabel,
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'mock',
                        child: Text(
                          context.l10n.mockProvider,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'openrouter_free',
                        enabled: _settings!.canActivateLive,
                        child: Text(
                          context.l10n.freeProvider,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: 'deepseek',
                        enabled: _settings!.canActivateDeepSeek,
                        child: Text(
                          context.l10n.deepseekProvider,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: _locked
                        ? null
                        : (provider) => setState(() => _provider = provider!),
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _model,
                    enabled: !_locked,
                    textDirection: TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: context.l10n.freeModelLabel,
                      helperText: context.l10n.freeModelHelp,
                      helperMaxLines: 3,
                    ),
                    validator: (text) =>
                        text != null &&
                            text.length <= 160 &&
                            RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9._:/-]*$')
                                .hasMatch(text.trim()) &&
                            (text.trim() == 'openrouter/free' ||
                                text.trim().endsWith(':free'))
                        ? null
                        : context.l10n.freeModelInvalid,
                  ),
                  const SizedBox(height: 18),
                  _number(
                    _output,
                    context.l10n.maxOutputTokens,
                    'output-limit',
                    2048,
                  ),
                  const SizedBox(height: 18),
                  _number(
                    _platform,
                    context.l10n.platformDailyLimit,
                    'platform-limit',
                    1000,
                  ),
                  const SizedBox(height: 18),
                  _number(
                    _account,
                    context.l10n.accountDailyLimit,
                    'account-limit',
                    100,
                  ),
                  const SizedBox(height: 18),
                  Text(
                    context.l10n.dailyAttemptCount(
                      _settings!.platformAttemptsToday,
                      _settings!.platformDailyLimit,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    context.l10n.trialLimitsNote,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed:
                        _locked ||
                            !_settings!.storageReady ||
                            _issue == _SettingsIssue.conflict
                        ? null
                        : _save,
                    icon: const Icon(Icons.save_outlined),
                    label: Text(context.l10n.saveAiSettings),
                  ),
                ],
              ),
            ),
          ],
          if (_saving) const LinearProgressIndicator(),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: _loading || _locked ? null : _load,
              icon: const Icon(Icons.refresh),
              label: Text(context.l10n.reloadAiSettings),
            ),
          ),
        ],
      ),
    ),
  );
}
