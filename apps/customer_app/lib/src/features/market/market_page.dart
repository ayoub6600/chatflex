import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// «سوق اليوم»: the dollar (cash and cheques, with its week), gold per gram
/// and fuel prices, and the customer's "tell me when it reaches …" alerts.
class MarketPage extends StatefulWidget {
  const MarketPage({super.key, required this.api, required this.signedIn});

  final ChatFlexApiClient api;
  final bool signedIn;

  @override
  State<MarketPage> createState() => _MarketPageState();
}

class _MarketPageState extends State<MarketPage> {
  Map<String, dynamic>? _market;
  List<Map<String, dynamic>> _alerts = const [];
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final market = await widget.api.market();
      final alerts = widget.signedIn
          ? await widget.api.priceAlerts().catchError(
              (_) => <Map<String, dynamic>>[],
            )
          : <Map<String, dynamic>>[];
      if (!mounted) return;
      setState(() {
        _market = market;
        _alerts = alerts;
        _failed = false;
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  /// Today's price of an alert item, as the server sent it.
  String? _priceOf(String item) {
    final market = _market;
    if (market == null) return null;
    if (item == 'usd') return (market['dollar'] as Map)['cash'] as String?;
    for (final gram in (market['gold'] as Map)['grams'] as List) {
      if ((gram as Map)['item'] == item) return gram['price'] as String?;
    }
    return null;
  }

  String _itemName(String item) {
    final l10n = context.l10n;
    return item == 'usd'
        ? l10n.marketItemUsd
        : l10n.marketItemGold(item.replaceAll('gold', ''));
  }

  Future<void> _addAlert() async {
    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => GlassSheet(
        child: _AlertSheet(
          api: widget.api,
          priceOf: _priceOf,
          itemName: _itemName,
        ),
      ),
    );
    if (saved != null && mounted) setState(() => _alerts = [saved, ..._alerts]);
  }

  Future<void> _rearm(Map<String, dynamic> alert) async {
    try {
      final updated = await widget.api.rearmPriceAlert(alert['id'] as int);
      if (!mounted) return;
      setState(() {
        _alerts = [
          for (final a in _alerts) a['id'] == alert['id'] ? updated : a,
        ];
      });
    } on DioException catch (error) {
      _snack(_alertError(context, error));
    }
  }

  Future<void> _delete(Map<String, dynamic> alert) async {
    final before = _alerts;
    setState(
      () => _alerts = [
        for (final a in _alerts)
          if (a['id'] != alert['id']) a,
      ],
    );
    try {
      await widget.api.deletePriceAlert(alert['id'] as int);
    } catch (_) {
      if (mounted) setState(() => _alerts = before);
    }
  }

  void _snack(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final market = _market;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.marketTitle)),
      floatingActionButton: widget.signedIn && market != null
          ? FloatingActionButton.extended(
              key: const ValueKey('market-add-alert'),
              backgroundColor: ChatFlexColors.orange,
              foregroundColor: Colors.white,
              onPressed: _addAlert,
              icon: const Icon(Icons.notifications_active_outlined),
              label: Text(l10n.marketAddAlert),
            )
          : null,
      body: RefreshIndicator(
        color: ChatFlexColors.orange,
        onRefresh: _load,
        child: ListView(
          key: const ValueKey('market-list'),
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
          children: [
            if (market == null && !_failed)
              const Padding(
                padding: EdgeInsets.all(48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (market == null)
              Padding(
                padding: const EdgeInsets.all(32),
                child: Text(l10n.marketLoadFailed, textAlign: TextAlign.center),
              )
            else ...[
              _DollarCard(dollar: (market['dollar'] as Map).cast()),
              const SizedBox(height: 12),
              _GoldCard(gold: (market['gold'] as Map).cast()),
              const SizedBox(height: 12),
              _FuelCard(fuel: (market['fuel'] as List).cast<Map>()),
              const SizedBox(height: 20),
              _sectionTitle(context, l10n.marketAlerts),
              if (!widget.signedIn)
                _note(context, l10n.marketAlertsSignIn)
              else if (_alerts.isEmpty)
                _note(context, l10n.marketAlertsEmpty)
              else
                for (final alert in _alerts) _alertTile(context, alert),
            ],
          ],
        ),
      ),
    );
  }

  Widget _alertTile(BuildContext context, Map<String, dynamic> alert) {
    final l10n = context.l10n;
    final active = alert['active'] == true;
    final threshold = '${alert['threshold']}';
    final rising = alert['direction'] == 'above';
    return Card(
      key: ValueKey('market-alert-${alert['id']}'),
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: Icon(
          active
              ? (rising
                    ? Icons.trending_up_rounded
                    : Icons.trending_down_rounded)
              : Icons.check_circle_rounded,
          color: active ? ChatFlexColors.orange : Colors.green,
        ),
        title: Text(_itemName('${alert['item']}')),
        subtitle: Text(
          active
              ? (rising
                    ? l10n.marketAlertAbove(threshold)
                    : l10n.marketAlertBelow(threshold))
              : l10n.marketAlertFired('${alert['triggered_price']}'),
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) =>
              action == 'rearm' ? _rearm(alert) : _delete(alert),
          itemBuilder: (_) => [
            if (!active)
              PopupMenuItem(value: 'rearm', child: Text(l10n.marketAlertRearm)),
            PopupMenuItem(value: 'delete', child: Text(l10n.marketAlertDelete)),
          ],
        ),
      ),
    );
  }
}

String _alertError(BuildContext context, DioException error) {
  final l10n = context.l10n;
  final body = error.response?.data;
  final text = body is Map ? '${body['errors'] ?? ''}' : '';
  if (text.contains('same_as_now')) return l10n.marketAlertSame;
  if (text.contains('too_many_alerts')) return l10n.marketAlertTooMany;
  if (text.contains('invalid_price')) return l10n.marketAlertInvalid;
  return l10n.marketAlertFailed;
}

/// "2026-12-14T03:10:00Z" → "05:10" in the phone's time (Libya for most).
String _clock(String? iso) {
  final time = iso == null ? null : DateTime.tryParse(iso)?.toLocal();
  if (time == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  final now = DateTime.now();
  final today =
      time.year == now.year && time.month == now.month && time.day == now.day;
  return today
      ? '${two(time.hour)}:${two(time.minute)}'
      : '${time.day}/${time.month} ${two(time.hour)}:${two(time.minute)}';
}

Widget _sectionTitle(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
  child: Text(
    text,
    style: Theme.of(context).textTheme.titleMedium
        ?.copyWith(fontWeight: FontWeight.w800),
  ),
);

Widget _note(BuildContext context, String text) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
  child: Text(
    text,
    style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
  ),
);

class _Panel extends StatelessWidget {
  const _Panel({required this.child, this.highlight = false});

  final Widget child;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        color: highlight ? null : scheme.surfaceContainerLow,
        gradient: highlight
            ? const LinearGradient(
                colors: [ChatFlexColors.orange, ChatFlexColors.amber],
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
              )
            : null,
      ),
      child: child,
    );
  }
}

class _DollarCard extends StatelessWidget {
  const _DollarCard({required this.dollar});

  final Map<String, dynamic> dollar;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final cash = dollar['cash'] as String?;
    final bank = dollar['bank'] as String?;
    final week = [
      for (final day in (dollar['week'] as List? ?? const []))
        double.tryParse('${(day as Map)['rate']}') ?? 0,
    ].where((v) => v > 0).toList();
    const white = Colors.white;
    return _Panel(
      highlight: true,
      child: Column(
        key: const ValueKey('market-dollar'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '💵 ${l10n.marketDollar}',
            style: const TextStyle(color: white, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                cash ?? '—',
                style: const TextStyle(
                  color: white,
                  fontSize: 44,
                  fontWeight: FontWeight.w900,
                  height: 1,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Text(
                  '${l10n.marketPerDollar} · ${l10n.marketCash}',
                  style: const TextStyle(color: white),
                ),
              ),
            ],
          ),
          if (bank != null) ...[
            const SizedBox(height: 6),
            Text(
              '${l10n.marketBank}: $bank',
              style: const TextStyle(color: white, fontWeight: FontWeight.w600),
            ),
          ],
          if (week.length >= 2) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 44,
              width: double.infinity,
              child: CustomPaint(painter: _Sparkline(week)),
            ),
            Text(
              l10n.marketWeek,
              style: TextStyle(
                color: white.withValues(alpha: .85),
                fontSize: 12,
              ),
            ),
          ],
          if (dollar['updated_at'] != null) ...[
            const SizedBox(height: 4),
            Text(
              l10n.marketUpdated(_clock(dollar['updated_at'] as String?)),
              style: TextStyle(
                color: white.withValues(alpha: .85),
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Sparkline extends CustomPainter {
  _Sparkline(this.values);

  final List<double> values;

  @override
  void paint(Canvas canvas, Size size) {
    final low = values.reduce((a, b) => a < b ? a : b);
    final high = values.reduce((a, b) => a > b ? a : b);
    final span = (high - low).abs() < 0.001 ? 1.0 : high - low;
    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final x = size.width * i / (values.length - 1);
      final y = size.height - (values[i] - low) / span * (size.height - 6) - 3;
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_Sparkline old) => old.values != values;
}

class _GoldCard extends StatelessWidget {
  const _GoldCard({required this.gold});

  final Map<String, dynamic> gold;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final grams = (gold['grams'] as List).cast<Map>();
    final ounce = gold['ounce_usd'];
    return _Panel(
      child: Column(
        key: const ValueKey('market-gold'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '🪙 ${l10n.marketGold}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final gram in grams)
                Expanded(
                  child: Container(
                    margin: const EdgeInsetsDirectional.only(end: 8),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFD4A017).withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        Text(
                          l10n.marketKarat('${gram['karat']}'),
                          style: TextStyle(color: scheme.onSurfaceVariant),
                        ),
                        const SizedBox(height: 4),
                        FittedBox(
                          child: Text(
                            '${gram['price'] ?? '—'}',
                            style: const TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            ounce == null
                ? l10n.marketUnavailable
                : l10n.marketGoldNote('$ounce'),
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
          if (gold['updated_at'] != null)
            Text(
              l10n.marketUpdated(_clock(gold['updated_at'] as String?)),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _FuelCard extends StatelessWidget {
  const _FuelCard({required this.fuel});

  final List<Map> fuel;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final english = Localizations.localeOf(context).languageCode == 'en';
    return _Panel(
      child: Column(
        key: const ValueKey('market-fuel'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '⛽ ${l10n.marketFuel}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          for (final row in fuel)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text('${row[english ? 'name_en' : 'name_ar']}'),
                  ),
                  Text(
                    '${row['price']}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w900,
                      fontSize: 18,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    l10n.marketPerUnit(
                      '${row[english ? 'unit_en' : 'unit_ar']}',
                    ),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Text(
            l10n.marketFuelNote,
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class _AlertSheet extends StatefulWidget {
  const _AlertSheet({
    required this.api,
    required this.priceOf,
    required this.itemName,
  });

  final ChatFlexApiClient api;
  final String? Function(String item) priceOf;
  final String Function(String item) itemName;

  @override
  State<_AlertSheet> createState() => _AlertSheetState();
}

class _AlertSheetState extends State<_AlertSheet> {
  static const _items = ['usd', 'gold21', 'gold18', 'gold24'];
  final _threshold = TextEditingController();
  String _item = 'usd';
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _threshold.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final typed = _threshold.text.trim();
    if (typed.isEmpty) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final alert = await widget.api.addPriceAlert(_item, typed);
      if (mounted) Navigator.pop(context, alert);
    } on DioException catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _alertError(context, error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final now = widget.priceOf(_item);
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.marketAddAlert,
            style: Theme.of(context).textTheme.titleLarge
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          Text(l10n.marketAlertItem),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final item in _items)
                ChoiceChip(
                  key: ValueKey('market-alert-item-$item'),
                  label: Text(widget.itemName(item)),
                  selected: _item == item,
                  onSelected: (_) => setState(() => _item = item),
                ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            key: const ValueKey('market-alert-threshold'),
            controller: _threshold,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[0-9٠-٩.,٫]')),
            ],
            decoration: InputDecoration(
              labelText: l10n.marketAlertThreshold,
              helperText: now == null ? null : l10n.marketAlertNow(now),
              errorText: _error,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onSubmitted: (_) => _save(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('market-alert-save'),
            style: FilledButton.styleFrom(
              backgroundColor: ChatFlexColors.orange,
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: _saving ? null : _save,
            child: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l10n.marketAlertSave),
          ),
        ],
      ),
    );
  }
}
