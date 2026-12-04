import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'admin_api.dart';

/// Owner console page for LYD plans, recharge card batches and manual grants.
class BillingPanel extends StatefulWidget {
  const BillingPanel({super.key, required this.api});
  final AdminApi api;
  @override
  State<BillingPanel> createState() => _BillingPanelState();
}

class _BillingPanelState extends State<BillingPanel> {
  List<BillingPlan>? _plans;
  ({int unused, int redeemed})? _cards;
  Map<String, dynamic>? _rate;
  bool _loading = true;
  bool _loadFailed = false;
  bool _busy = false;
  String? _notice;
  bool _noticeIsError = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final plans = await widget.api.billingPlans();
      final cards = await widget.api.cardCounts();
      Map<String, dynamic>? rate;
      try {
        rate = await widget.api.exchangeRate();
      } catch (_) {
        // An older server has no exchange rate yet; plans still work in dinars.
      }
      if (!mounted) return;
      setState(() {
        _plans = plans;
        _cards = cards;
        _rate = rate;
      });
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _say(String text, {bool error = false}) => setState(() {
    _notice = text;
    _noticeIsError = error;
  });

  Future<T?> _guard<T>(Future<T> Function() action) async {
    if (_busy) return null;
    setState(() {
      _busy = true;
      _notice = null;
    });
    try {
      return await action();
    } catch (_) {
      if (mounted) _say(context.l10n.teachingSaveError, error: true);
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editPlan([BillingPlan? plan]) async {
    final draft = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) => _PlanDialog(plan: plan),
    );
    if (draft == null || !mounted) return;
    final saved = await _guard(() => widget.api.savePlan(draft, id: plan?.id));
    if (saved != null && mounted) {
      _say(context.l10n.planSaved);
      await _load();
    }
  }

  Future<void> _changeRate() async {
    final l10n = context.l10n;
    final rate = await showDialog<String>(
      context: context,
      builder: (context) => _RateDialog(
        current: _rate?['rate'] as String?,
        title: l10n.changeRate,
        label: l10n.exchangeRateLabel,
        invalid: l10n.rateInvalid,
        save: l10n.saveRate,
        fieldKey: 'exchange-rate-field',
        min: 1000,
        max: 100000,
      ),
    );
    if (rate == null || !mounted) return;
    final repriced = await _guard(() => widget.api.setExchangeRate(rate));
    if (repriced == null || !mounted) return;
    if (repriced < 0) {
      _say(context.l10n.rateInvalid, error: true);
      return;
    }
    _say(context.l10n.exchangeRateSaved(repriced));
    await _load();
  }

  Future<void> _changeMargin() async {
    final l10n = context.l10n;
    final margin = await showDialog<String>(
      context: context,
      builder: (context) => _RateDialog(
        current: _rate?['margin'] as String? ?? '0',
        title: l10n.changeMargin,
        label: l10n.marginLabel,
        invalid: l10n.marginInvalid,
        save: l10n.saveMargin,
        fieldKey: 'margin-field',
        min: 0,
        max: 5000,
      ),
    );
    if (margin == null || !mounted) return;
    final repriced = await _guard(() => widget.api.setRateMargin(margin));
    if (repriced == null || !mounted) return;
    if (repriced < 0) {
      _say(context.l10n.marginInvalid, error: true);
      return;
    }
    _say(context.l10n.exchangeRateSaved(repriced));
    await _load();
  }

  Future<void> _refreshRate() async {
    final current = await _guard(() => widget.api.refreshExchangeRate());
    if (current == null || !mounted) return;
    await _load();
  }

  String _rateSource(Map<String, dynamic> rate) {
    final l10n = context.l10n;
    final market = rate['market'] as String? ?? rate['rate'] as String;
    final margin = rate['margin'] as String? ?? '0';
    final ref = rate['source_ref'] as String?;
    if (rate['source'] == 'telegram' && ref != null) {
      return l10n.rateSourceTelegram(ref.split('/').first, market, margin);
    }
    return l10n.rateSourceManual(market, margin);
  }

  Future<void> _generate() async {
    final plans = _plans ?? const <BillingPlan>[];
    if (plans.isEmpty) return;
    final request = await showDialog<({int planId, int count, String batch})>(
      context: context,
      builder: (context) => _CardsDialog(plans: plans),
    );
    if (request == null || !mounted) return;
    final codes = await _guard(
      () => widget.api.generateCards(
        planId: request.planId,
        count: request.count,
        batch: request.batch,
      ),
    );
    if (codes == null || !mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(context.l10n.cardsGenerated(codes.length)),
        content: SizedBox(
          width: 320,
          height: 280,
          child: SingleChildScrollView(
            child: SelectableText(
              codes.join('\n'),
              key: const ValueKey('generated-codes'),
              textDirection: TextDirection.ltr,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ),
        ),
        actions: [
          TextButton.icon(
            onPressed: () =>
                Clipboard.setData(ClipboardData(text: codes.join('\n'))),
            icon: const Icon(Icons.copy),
            label: Text(context.l10n.copyCards),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.l10n.close),
          ),
        ],
      ),
    );
    await _load();
  }

  Future<void> _grant() async {
    final plans = _plans ?? const <BillingPlan>[];
    if (plans.isEmpty) return;
    final request =
        await showDialog<({String email, int planId, String reference})>(
          context: context,
          builder: (context) => _GrantDialog(plans: plans),
        );
    if (request == null || !mounted) return;
    final granted = await _guard(
      () => widget.api.grantPlan(
        email: request.email,
        planId: request.planId,
        reference: request.reference,
      ),
    );
    if (granted == null || !mounted) return;
    _say(
      granted ? context.l10n.grantDone : context.l10n.userNotFound,
      error: !granted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final plans = _plans ?? const <BillingPlan>[];
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text(
          l10n.adminPlansTitle,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Text(l10n.plansIntro),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.icon(
              onPressed: _busy || _loading ? null : () => _editPlan(),
              icon: const Icon(Icons.add),
              label: Text(l10n.addPlan),
            ),
            OutlinedButton.icon(
              onPressed: _busy || plans.isEmpty ? null : _generate,
              icon: const Icon(Icons.credit_card_outlined),
              label: Text(l10n.generateCards),
            ),
            OutlinedButton.icon(
              onPressed: _busy || plans.isEmpty ? null : _grant,
              icon: const Icon(Icons.person_add_alt_outlined),
              label: Text(l10n.grantPlan),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_loading || _busy) const LinearProgressIndicator(),
        if (_notice != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                _notice!,
                style: TextStyle(
                  color: _noticeIsError ? scheme.error : scheme.primary,
                ),
              ),
            ),
          ),
        if (_loadFailed && !_loading)
          Text(l10n.teachingLoadError, style: TextStyle(color: scheme.error)),
        if (!_loading && !_loadFailed) ...[
          if (_cards != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(l10n.cardsStatus(_cards!.unused, _cards!.redeemed)),
            ),
          if (plans.isEmpty) Text(l10n.noPlans),
          for (final plan in plans)
            Card(
              child: ListTile(
                title: Text(arabic ? plan.nameAr : plan.nameEn),
                subtitle: Text(
                  plan.usd == null
                      ? l10n.planSummary(
                          plan.price,
                          plan.periodDays,
                          plan.messageUnits,
                        )
                      : l10n.planUsdSuffix(
                          l10n.planSummary(
                            plan.price,
                            plan.periodDays,
                            plan.messageUnits,
                          ),
                          plan.usd!,
                        ),
                ),
                trailing: Chip(
                  label: Text(plan.active ? l10n.planVisible : l10n.planHidden),
                ),
                onTap: _busy ? null : () => _editPlan(plan),
              ),
            ),
          Card(
            key: const ValueKey('exchange-rate'),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ListTile(
                    leading: const Icon(Icons.currency_exchange),
                    title: Text(
                      _rate == null
                          ? l10n.exchangeRateUnset
                          : l10n.exchangeRateTitle(_rate!['rate'] as String),
                    ),
                    subtitle: Text(
                      _rate == null
                          ? l10n.exchangeRateNote
                          : '${_rateSource(_rate!)}\n${l10n.exchangeRateNote}',
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          onPressed: _busy ? null : _refreshRate,
                          icon: const Icon(Icons.sync),
                          label: Text(l10n.refreshRate),
                        ),
                        TextButton(
                          onPressed: _busy ? null : _changeMargin,
                          child: Text(l10n.changeMargin),
                        ),
                        TextButton(
                          onPressed: _busy ? null : _changeRate,
                          child: Text(l10n.changeRate),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
            label: Text(l10n.refresh),
          ),
        ),
      ],
    );
  }
}

int? _integer(String text) => int.tryParse(
  text.trim().replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
    final unit = match[0]!.codeUnitAt(0);
    return '${unit >= 0x6f0 ? unit - 0x6f0 : unit - 0x660}';
  }),
);

/// Parses a dinar amount such as "15", "7.5" or "٧٫٥" into dirhams.
int? priceToMinor(String text) {
  final normalized = text
      .trim()
      .replaceAll('٫', '.')
      .replaceAll(',', '.')
      .replaceAllMapped(RegExp(r'[٠-٩۰-۹]'), (match) {
        final unit = match[0]!.codeUnitAt(0);
        return '${unit >= 0x6f0 ? unit - 0x6f0 : unit - 0x660}';
      });
  final match = RegExp(r'^(\d{1,6})(?:\.(\d{1,3}))?$').firstMatch(normalized);
  if (match == null) return null;
  return int.parse(match[1]!) * 1000 +
      int.parse((match[2] ?? '').padRight(3, '0'));
}

/// Parses a dollar amount such as "1.5" or "٢" into cents; null when invalid or zero.
int? usdToCents(String text) {
  final minor = priceToMinor(text);
  if (minor == null || minor % 10 != 0 || minor == 0) return null;
  return minor ~/ 10;
}

/// Asks for a dinar amount: the dollar rate or the margin on top of it.
class _RateDialog extends StatefulWidget {
  const _RateDialog({
    this.current,
    required this.title,
    required this.label,
    required this.invalid,
    required this.save,
    required this.fieldKey,
    required this.min,
    required this.max,
  });
  final String? current;
  final String title;
  final String label;
  final String invalid;
  final String save;
  final String fieldKey;

  /// Allowed range in thousandths of a dinar.
  final int min;
  final int max;
  @override
  State<_RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<_RateDialog> {
  final _form = GlobalKey<FormState>();
  late final _rate = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _rate.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.title),
      content: Form(
        key: _form,
        child: TextFormField(
          key: ValueKey(widget.fieldKey),
          controller: _rate,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textDirection: TextDirection.ltr,
          decoration: InputDecoration(labelText: widget.label),
          validator: (value) {
            final minor = priceToMinor(value ?? '');
            return minor == null || minor < widget.min || minor > widget.max
                ? widget.invalid
                : null;
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            final minor = priceToMinor(_rate.text)!;
            final fraction = '${minor % 1000}'.padLeft(3, '0');
            Navigator.pop(context, '${minor ~/ 1000}.$fraction');
          },
          child: Text(widget.save),
        ),
      ],
    );
  }
}

class _PlanDialog extends StatefulWidget {
  const _PlanDialog({this.plan});
  final BillingPlan? plan;
  @override
  State<_PlanDialog> createState() => _PlanDialogState();
}

class _PlanDialogState extends State<_PlanDialog> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.plan?.code);
  late final _nameAr = TextEditingController(text: widget.plan?.nameAr);
  late final _nameEn = TextEditingController(text: widget.plan?.nameEn);
  late final _price = TextEditingController(text: widget.plan?.price);
  late final _usd = TextEditingController(text: widget.plan?.usd);
  late final _days = TextEditingController(
    text: widget.plan == null ? '30' : '${widget.plan!.periodDays}',
  );
  late final _messages = TextEditingController(
    text: widget.plan == null ? '' : '${widget.plan!.messageUnits}',
  );
  late bool _active = widget.plan?.active ?? false;

  @override
  void dispose() {
    for (final controller in [
      _code,
      _nameAr,
      _nameEn,
      _price,
      _usd,
      _days,
      _messages,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  String? _text(String? value) => (value ?? '').trim().length < 2
      ? context.l10n.teachingFieldRequired
      : null;

  String? Function(String?) _range(int max) => (value) {
    final number = _integer(value ?? '');
    return number == null || number < 1 || number > max
        ? context.l10n.integerRange(1, max)
        : null;
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(widget.plan == null ? l10n.addPlan : l10n.editPlan),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const ValueKey('plan-code'),
                controller: _code,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.planCode),
                validator: (value) =>
                    RegExp(r'^[a-z0-9_-]{1,40}$').hasMatch((value ?? '').trim())
                    ? null
                    : l10n.codeInvalid,
              ),
              TextFormField(
                key: const ValueKey('plan-name-ar'),
                controller: _nameAr,
                decoration: InputDecoration(labelText: l10n.planNameAr),
                validator: _text,
              ),
              TextFormField(
                key: const ValueKey('plan-name-en'),
                controller: _nameEn,
                decoration: InputDecoration(labelText: l10n.planNameEn),
                validator: _text,
              ),
              TextFormField(
                key: const ValueKey('plan-price'),
                controller: _price,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.planPrice),
                validator: (value) => priceToMinor(value ?? '') == null
                    ? l10n.priceInvalid
                    : null,
              ),
              TextFormField(
                key: const ValueKey('plan-usd'),
                controller: _usd,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: l10n.planUsdPrice,
                  helperText: l10n.planUsdHint,
                  helperMaxLines: 2,
                ),
                validator: (value) =>
                    (value ?? '').trim().isEmpty || usdToCents(value!) != null
                    ? null
                    : l10n.priceInvalid,
              ),
              TextFormField(
                key: const ValueKey('plan-days'),
                controller: _days,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.planDays),
                validator: _range(366),
              ),
              TextFormField(
                key: const ValueKey('plan-messages'),
                controller: _messages,
                keyboardType: TextInputType.number,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(labelText: l10n.planMessages),
                validator: _range(1000000),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (value) => setState(() => _active = value),
                title: Text(_active ? l10n.planVisible : l10n.planHidden),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, {
              'code': _code.text.trim(),
              'name_ar': _nameAr.text.trim(),
              'name_en': _nameEn.text.trim(),
              'price_minor': priceToMinor(_price.text),
              'price_usd_cents': _usd.text.trim().isEmpty
                  ? null
                  : usdToCents(_usd.text),
              'period_days': _integer(_days.text),
              'message_units': _integer(_messages.text),
              'active': _active,
            });
          },
          child: Text(l10n.savePlan),
        ),
      ],
    );
  }
}

class _CardsDialog extends StatefulWidget {
  const _CardsDialog({required this.plans});
  final List<BillingPlan> plans;
  @override
  State<_CardsDialog> createState() => _CardsDialogState();
}

class _CardsDialogState extends State<_CardsDialog> {
  final _form = GlobalKey<FormState>();
  final _batch = TextEditingController();
  final _count = TextEditingController(text: '10');
  late int _planId = widget.plans.first.id;

  @override
  void dispose() {
    _batch.dispose();
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return AlertDialog(
      title: Text(l10n.generateCards),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<int>(
              initialValue: _planId,
              isExpanded: true,
              decoration: InputDecoration(labelText: l10n.planField),
              items: [
                for (final plan in widget.plans)
                  DropdownMenuItem(
                    value: plan.id,
                    child: Text(
                      arabic ? plan.nameAr : plan.nameEn,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _planId = value!),
            ),
            TextFormField(
              key: const ValueKey('card-batch'),
              controller: _batch,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l10n.cardBatch),
              validator: (value) =>
                  RegExp(r'^[A-Za-z0-9_-]{1,40}$')
                      .hasMatch((value ?? '').trim())
                  ? null
                  : l10n.codeInvalid,
            ),
            TextFormField(
              key: const ValueKey('card-count'),
              controller: _count,
              keyboardType: TextInputType.number,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l10n.cardCount),
              validator: (value) {
                final number = _integer(value ?? '');
                return number == null || number < 1 || number > 500
                    ? l10n.integerRange(1, 500)
                    : null;
              },
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, (
              planId: _planId,
              count: _integer(_count.text)!,
              batch: _batch.text.trim(),
            ));
          },
          child: Text(l10n.generateCards),
        ),
      ],
    );
  }
}

class _GrantDialog extends StatefulWidget {
  const _GrantDialog({required this.plans});
  final List<BillingPlan> plans;
  @override
  State<_GrantDialog> createState() => _GrantDialogState();
}

class _GrantDialogState extends State<_GrantDialog> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _reference = TextEditingController();
  late int _planId = widget.plans.first.id;

  @override
  void dispose() {
    _email.dispose();
    _reference.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return AlertDialog(
      title: Text(l10n.grantPlan),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextFormField(
              key: const ValueKey('grant-email'),
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              textDirection: TextDirection.ltr,
              decoration: InputDecoration(labelText: l10n.customerEmail),
              validator: (value) => (value ?? '').contains('@')
                  ? null
                  : l10n.teachingFieldRequired,
            ),
            DropdownButtonFormField<int>(
              initialValue: _planId,
              isExpanded: true,
              decoration: InputDecoration(labelText: l10n.planField),
              items: [
                for (final plan in widget.plans)
                  DropdownMenuItem(
                    value: plan.id,
                    child: Text(
                      arabic ? plan.nameAr : plan.nameEn,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _planId = value!),
            ),
            TextFormField(
              key: const ValueKey('grant-reference'),
              controller: _reference,
              decoration: InputDecoration(labelText: l10n.paymentReference),
              validator: (value) => (value ?? '').trim().length < 2
                  ? l10n.teachingFieldRequired
                  : null,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, (
              email: _email.text.trim(),
              planId: _planId,
              reference: _reference.text.trim(),
            ));
          },
          child: Text(l10n.grantPlan),
        ),
      ],
    );
  }
}
