import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';

import 'current_location.dart';
import 'offer_card.dart';

/// An order waiting for the person's current location: one button, then the
/// price card takes its place.
class LocateCard extends StatefulWidget {
  const LocateCard({
    super.key,
    required this.api,
    required this.quote,
    this.share = shareCurrentLocation,
  });

  final ChatFlexApiClient api;
  final Map<String, dynamic> quote;

  /// Opens the location page and waits (replaced in tests).
  final Future<bool> Function(
    ChatFlexApiClient api, {
    required bool Function() active,
  })
  share;

  @override
  State<LocateCard> createState() => _LocateCardState();
}

class _LocateCardState extends State<LocateCard> {
  bool _busy = false;
  String? _problem;
  Map<String, dynamic>? _ready;

  Future<void> _use() async {
    final id = widget.quote['id'];
    if (id is! int || _busy) return;
    setState(() {
      _busy = true;
      _problem = null;
    });
    String? problem;
    Map<String, dynamic>? ready;
    if (await widget.share(widget.api, active: () => mounted)) {
      try {
        ready = await widget.api.locateQuote(id);
      } catch (error) {
        final data = error is DioException ? error.response?.data : null;
        final reason = data is Map ? data['message_ar'] : null;
        if (reason is String && reason.isNotEmpty) problem = reason;
      }
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _ready = ready;
      _problem = ready == null ? problem ?? context.l10n.locateFailed : null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ready = _ready;
    if (ready != null) {
      return OfferCard(
        key: ValueKey('offer-${ready['id']}'),
        api: widget.api,
        quote: ready,
      );
    }
    final l10n = context.l10n;
    final theme = Theme.of(context);
    return Container(
      key: const ValueKey('locate-card'),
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
          Row(
            children: [
              const Icon(
                Icons.location_on_rounded,
                color: ChatFlexColors.orange,
                size: 28,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.quote['app'] == 'taxista'
                          ? l10n.locateTitle
                          : l10n.locateDeliverTitle,
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(l10n.locateHint, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            key: const ValueKey('locate-use'),
            onPressed: _busy ? null : _use,
            icon: _busy
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location_rounded),
            label: Text(_busy ? l10n.locateWaiting : l10n.locateButton),
          ),
          if (_problem != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _problem!,
                key: const ValueKey('locate-problem'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
