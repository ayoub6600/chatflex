import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'route_map.dart';

/// Dinar thousandths as "25 د.ل" / "12.5 د.ل".
String dinars(int minor) {
  final whole = minor ~/ 1000;
  final rest = (minor % 1000)
      .toString()
      .padLeft(3, '0')
      .replaceAll(RegExp(r'0+$'), '');
  return rest.isEmpty ? '$whole د.ل' : '$whole.$rest د.ل';
}

/// An order one of our own apps prepared. Nothing is ordered until the
/// person taps «تأكيد».
class OfferCard extends StatefulWidget {
  const OfferCard({super.key, required this.api, required this.quote});

  final ChatFlexApiClient api;
  final Map<String, dynamic> quote;

  @override
  State<OfferCard> createState() => _OfferCardState();
}

/// A route point from the server, or null without coordinates.
MapPoint? _point(Object? spot) {
  if (spot is! Map) return null;
  final lat = spot['lat'];
  final lng = spot['lng'];
  return lat is num && lng is num
      ? (lat: lat.toDouble(), lng: lng.toDouble())
      : null;
}

String? _reasonOf(Object error) {
  final data = error is DioException ? error.response?.data : null;
  final reason = data is Map ? data['message_ar'] : null;
  return reason is String && reason.isNotEmpty ? reason : null;
}

class _OfferCardState extends State<OfferCard> {
  bool _busy = false;
  String? _ordered;
  bool _failed = false;

  /// The app's own reason, such as «عندك رحلة مفتوحة».
  String? _reason;

  /// The quote as shown now (another ride type replaces it).
  late Map<String, dynamic> _quote = widget.quote;

  /// The destination the person may keep after ordering.
  Map? _savePlace;

  /// null = not asked yet, true = saved, false = failed.
  bool? _saved;
  String? _saveReason;

  Future<void> _confirm() async {
    final id = _quote['id'];
    if (id is! int || _busy) return;
    setState(() => _busy = true);
    try {
      final order = await widget.api.confirmQuote(id);
      if (!mounted) return;
      setState(() {
        _ordered = '${order['summary'] ?? ''}'.trim();
        final place = order['save_place'];
        _savePlace = place is Map && _point(place) != null ? place : null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _failed = true;
          _reason = _reasonOf(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickRide(String rideType) async {
    final id = _quote['id'];
    if (id is! int || _busy || rideType == _quote['ride_type']) return;
    setState(() => _busy = true);
    try {
      final fresh = await widget.api.requote(id, rideType);
      if (mounted) setState(() => _quote = fresh);
    } catch (error) {
      final reason = _reasonOf(error);
      if (mounted && reason != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(reason)));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final place = _savePlace;
    final point = _point(place);
    if (place == null || point == null) return;
    final name = await showDialog<String>(
      context: context,
      builder: (context) => _PlaceNameDialog(),
    );
    if (name == null || name.trim().isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.api.savePlace(
        '${_quote['app']}',
        name: name.trim(),
        text: '${place['text']}',
        lat: point.lat,
        lng: point.lng,
      );
      if (mounted) setState(() => _saved = true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saved = false;
          _saveReason = _reasonOf(error);
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final quote = _quote;
    final lines = (quote['lines'] as List? ?? const []).whereType<Map>();
    final total = quote['total_minor'];
    final payment = '${quote['payment'] ?? ''}';
    final route = quote['route'] is Map ? quote['route'] as Map : const {};
    final from = route['from'] is Map ? route['from'] as Map : null;
    final to = route['to'] is Map ? route['to'] as Map : null;
    final fromPoint = _point(from);
    final openRide = quote['open_ride'] == true;
    final meter = quote['meter'] is Map ? quote['meter'] as Map : null;
    final options = (quote['options'] as List? ?? const [])
        .whereType<Map>()
        .where((o) => o['ride_type'] is String)
        .toList();
    final small = theme.textTheme.bodySmall;
    return Container(
      key: const ValueKey('offer-card'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(14),
      constraints: const BoxConstraints(maxWidth: 420),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: .6),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: ChatFlexColors.orange.withValues(alpha: .5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${quote['app_name'] ?? ''}',
            style: theme.textTheme.titleMedium,
          ),
          if ('${quote['summary'] ?? ''}'.isNotEmpty)
            Text('${quote['summary']}', style: small),
          if (fromPoint != null) ...[
            const SizedBox(height: 8),
            RouteMap(from: fromPoint, to: _point(to)),
          ],
          if (from != null) ...[
            const SizedBox(height: 6),
            Text(l10n.offerFrom('${from['text'] ?? ''}')),
            Text(
              openRide
                  ? l10n.offerOpenRide
                  : l10n.offerTo('${to?['text'] ?? ''}'),
              key: const ValueKey('offer-to'),
            ),
          ],
          if (options.length > 1) ...[
            const SizedBox(height: 8),
            Text(l10n.offerRideType, style: small),
            Wrap(
              spacing: 6,
              children: [
                for (final option in options)
                  ChoiceChip(
                    key: ValueKey('ride-${option['ride_type']}'),
                    label: Text(
                      option['price_minor'] is int
                          ? '${option['title']} · ${dinars(option['price_minor'] as int)}'
                          : '${option['title']}',
                    ),
                    selected: option['ride_type'] == quote['ride_type'],
                    onSelected: _ordered != null || _busy
                        ? null
                        : (_) => _pickRide(option['ride_type'] as String),
                  ),
              ],
            ),
          ] else if ('${quote['ride_type_title'] ?? ''}'.isNotEmpty)
            Text(
              '${l10n.offerRideType}: ${quote['ride_type_title']}',
              style: small,
            ),
          const SizedBox(height: 8),
          for (final line in lines)
            Row(
              children: [
                Expanded(child: Text('${line['qty'] ?? 1}× ${line['title']}')),
                if (line['price_minor'] is int)
                  Text(dinars(line['price_minor'] as int)),
              ],
            ),
          const Divider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.offerTotal,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              if (total is int)
                Text(
                  dinars(total),
                  key: const ValueKey('offer-total'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                )
              else if (openRide)
                Text(
                  l10n.offerByMeter,
                  key: const ValueKey('offer-total'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
            ],
          ),
          if (openRide && meter?['text'] is String)
            Text('${meter!['text']}', style: small)
          else if (openRide &&
              meter?['opening_minor'] is int &&
              meter?['per_km_minor'] is int)
            Text(
              l10n.offerMeter(
                dinars(meter!['opening_minor'] as int),
                dinars(meter['per_km_minor'] as int),
              ),
              style: small,
            ),
          if (payment.isNotEmpty) Text(payment, style: small),
          const SizedBox(height: 10),
          if (_ordered != null) ...[
            Text(
              _ordered!.isEmpty
                  ? l10n.offerOrdered
                  : '${l10n.offerOrdered} $_ordered',
              key: const ValueKey('offer-ordered'),
            ),
            if (_savePlace != null && _saved == null) ...[
              const SizedBox(height: 8),
              Text(l10n.offerSaveAsk, key: const ValueKey('offer-save-ask')),
              Row(
                children: [
                  TextButton(
                    key: const ValueKey('offer-save'),
                    onPressed: _busy ? null : _save,
                    child: Text(l10n.offerSave),
                  ),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() => _savePlace = null),
                    child: Text(l10n.offerNo),
                  ),
                ],
              ),
            ] else if (_saved != null)
              Text(
                _saved!
                    ? l10n.offerSaved
                    : (_saveReason ?? l10n.offerSaveFailed),
                key: const ValueKey('offer-save-result'),
                style: small,
              ),
          ] else if (_failed)
            Text(
              _reason ?? l10n.offerFailed,
              key: const ValueKey('offer-failed'),
            )
          else
            FilledButton(
              key: const ValueKey('offer-confirm'),
              onPressed: _busy ? null : _confirm,
              child: _busy
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(l10n.offerConfirm),
            ),
        ],
      ),
    );
  }
}

/// Asks what to call the saved place, with the two usual names ready.
class _PlaceNameDialog extends StatefulWidget {
  @override
  State<_PlaceNameDialog> createState() => _PlaceNameDialogState();
}

class _PlaceNameDialogState extends State<_PlaceNameDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return AlertDialog(
      title: Text(l10n.offerSaveName),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const ValueKey('place-name'),
            controller: _name,
            maxLength: 40,
            autofocus: true,
            decoration: InputDecoration(hintText: l10n.offerSaveHint),
          ),
          Wrap(
            spacing: 6,
            children: [
              for (final name in [l10n.offerHome, l10n.offerWork])
                ActionChip(
                  label: Text(name),
                  onPressed: () => Navigator.of(context).pop(name),
                ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.offerCancel),
        ),
        FilledButton(
          key: const ValueKey('place-name-save'),
          onPressed: () => Navigator.of(context).pop(_name.text),
          child: Text(l10n.offerSave),
        ),
      ],
    );
  }
}
