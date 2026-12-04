import 'dart:typed_data';

import 'package:design_system/design_system.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'subscribe_sheet.dart';

/// A picked picture: its bytes and file name.
typedef PickedImage = ({Uint8List bytes, String name});

/// What paying by bank transfer (LYPay) needs from the server and the phone.
class LypayTransfer {
  const LypayTransfer({
    required this.load,
    required this.plans,
    required this.send,
    required this.pickImage,
  });

  final Future<Map<String, dynamic>> Function() load;
  final Future<List<Map<String, dynamic>>> Function() plans;
  final Future<Map<String, dynamic>> Function({
    required String planCode,
    required Uint8List receipt,
    required String filename,
  })
  send;
  final Future<PickedImage?> Function() pickImage;
}

/// Transfer from your bank app, upload the receipt, and the owner activates
/// the plan once the money is checked. Ported from Otlop's LYPay top-up.
class LypayPage extends StatefulWidget {
  const LypayPage({super.key, required this.transfer});
  final LypayTransfer transfer;

  @override
  State<LypayPage> createState() => _LypayPageState();
}

class _LypayPageState extends State<LypayPage> {
  late Future<(Map<String, dynamic>, List<Map<String, dynamic>>)> _data =
      _load();
  String? _plan;
  PickedImage? _receipt;
  bool _sending = false;
  String? _error;

  Future<(Map<String, dynamic>, List<Map<String, dynamic>>)> _load() async =>
      (await widget.transfer.load(), await widget.transfer.plans());

  Future<void> _pick() async {
    final picked = await widget.transfer.pickImage();
    if (picked != null && mounted) {
      setState(() {
        _receipt = picked;
        _error = null;
      });
    }
  }

  Future<void> _send() async {
    final l10n = context.l10n;
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final request = await widget.transfer.send(
        planCode: _plan!,
        receipt: _receipt!.bytes,
        filename: _receipt!.name,
      );
      if (!mounted) return;
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text(l10n.transferSent('${request['reference']}'))),
      );
      setState(() {
        _receipt = null;
        _data = _load();
      });
    } on DioException catch (error) {
      final code = (error.response?.data is Map)
          ? (error.response!.data as Map)['code']
          : null;
      if (!mounted) return;
      setState(() {
        _error = code == 'invalid_receipt'
            ? l10n.transferInvalidReceipt
            : l10n.transferError;
        if (code == 'open_request_exists') _data = _load();
      });
    } catch (_) {
      if (mounted) setState(() => _error = l10n.transferError);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.transferTitle)),
      body: FutureBuilder<(Map<String, dynamic>, List<Map<String, dynamic>>)>(
        future: _data,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: TextButton(
                onPressed: () => setState(() => _data = _load()),
                child: Text(l10n.plansLoadError),
              ),
            );
          }
          final (info, plans) = snapshot.data!;
          return SafeArea(
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
              children: _content(context, info, plans),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _content(
    BuildContext context,
    Map<String, dynamic> info,
    List<Map<String, dynamic>> plans,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final open = info['open_request'] as Map<String, dynamic>?;
    final last = info['last_request'] as Map<String, dynamic>?;
    final account = info['account'] as Map<String, dynamic>?;
    if (open != null) {
      return [
        _Notice(
          key: const ValueKey('transfer-pending'),
          icon: Icons.hourglass_bottom_rounded,
          color: ChatFlexColors.amber,
          text: l10n.transferPending(open['reference'] as String),
        ),
      ];
    }
    if (info['available'] != true || account == null) {
      return [Text(l10n.cardPaymentUnavailable)];
    }
    final plan = plans.where((p) => p['code'] == _plan).firstOrNull;
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    return [
      if (last?['status'] == 'rejected')
        _Notice(
          icon: Icons.info_outline_rounded,
          color: theme.colorScheme.error,
          text: l10n.transferRejected('${last!['reject_reason']}'),
        ),
      if (last?['status'] == 'approved' && last?['reference'] != null)
        _Notice(
          icon: Icons.check_circle_rounded,
          color: Colors.green.shade600,
          text: l10n.transferApproved,
        ),
      Text(l10n.transferSteps, style: const TextStyle(height: 1.7)),
      const SizedBox(height: 16),
      Text(l10n.choosePlan, style: theme.textTheme.titleSmall),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final item in plans)
            ChoiceChip(
              key: ValueKey('transfer-plan-${item['code']}'),
              label: Text(
                '${arabic ? item['name_ar'] : item['name_en']} · '
                '${l10n.planPriceLyd(SubscribeSheet.dinars(item['price_minor'] as int))}',
              ),
              selected: _plan == item['code'],
              onSelected: (_) => setState(() => _plan = item['code'] as String),
            ),
        ],
      ),
      const SizedBox(height: 16),
      GlassPanel(
        tint: ChatFlexColors.orange,
        shadow: false,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (plan != null)
              _CopyRow(
                label: l10n.transferAmount,
                value: SubscribeSheet.dinars(plan['price_minor'] as int),
                suffix: ' د.ل',
              ),
            if (account['bank_name'] != null)
              _CopyRow(
                label: l10n.transferBank,
                value: '${account['bank_name']}',
                copy: false,
              ),
            if (account['account_name'] != null)
              _CopyRow(
                label: l10n.transferAccountName,
                value: '${account['account_name']}',
              ),
            if (account['account_number'] != null)
              _CopyRow(
                label: l10n.transferAccountNumber,
                value: '${account['account_number']}',
                ltr: true,
              ),
            if (account['iban'] != null)
              _CopyRow(
                label: l10n.transferIban,
                value: '${account['iban']}',
                ltr: true,
              ),
            if (account['note'] != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '${account['note']}',
                  style: theme.textTheme.bodySmall,
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        key: const ValueKey('transfer-pick'),
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _sending ? null : _pick,
        icon: Icon(
          _receipt == null
              ? Icons.add_photo_alternate_outlined
              : Icons.check_circle_outline,
        ),
        label: Text(
          _receipt == null
              ? l10n.attachReceipt
              : '${l10n.changeReceipt} · ${_receipt!.name}',
          overflow: TextOverflow.ellipsis,
        ),
      ),
      if (_receipt != null) ...[
        const SizedBox(height: 12),
        ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: Image.memory(
            _receipt!.bytes,
            height: 220,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
      ],
      if (_error != null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(
            _error!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton(
        key: const ValueKey('transfer-send'),
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        onPressed: _plan == null || _receipt == null || _sending ? null : _send,
        child: _sending
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5),
              )
            : Text(l10n.sendReceipt),
      ),
    ];
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    super.key,
    required this.icon,
    required this.color,
    required this.text,
  });
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 16),
    child: GlassPanel(
      tint: color,
      shadow: false,
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          Icon(icon, color: color),
          const SizedBox(width: 10),
          Expanded(child: Semantics(liveRegion: true, child: Text(text))),
        ],
      ),
    ),
  );
}

class _CopyRow extends StatelessWidget {
  const _CopyRow({
    required this.label,
    required this.value,
    this.suffix = '',
    this.copy = true,
    this.ltr = false,
  });
  final String label;
  final String value;
  final String suffix;
  final bool copy;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: theme.textTheme.bodySmall),
              Text(
                '$value$suffix',
                textDirection: ltr ? TextDirection.ltr : null,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
        if (copy)
          IconButton(
            tooltip: context.l10n.copied,
            icon: const Icon(Icons.copy_rounded, size: 20),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: value));
              ScaffoldMessenger.maybeOf(context)
                  ?.showSnackBar(SnackBar(content: Text(context.l10n.copied)));
            },
          ),
      ],
    );
  }
}
