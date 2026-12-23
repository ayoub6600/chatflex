import 'package:flutter/material.dart';

import '../study/study_common.dart';

/// What the customer picked in the report sheet (App Store guideline 1.2).
class ReportChoice {
  const ReportChoice(this.reason, this.note, {this.block = false});

  /// One of the server's reasons: sexual, violence, hate, harassment,
  /// self_harm, illegal, spam, other.
  final String reason;
  final String? note;

  /// Only offered for another student: block them too.
  final bool block;
}

/// «بلّغ»: pick why, add a note if you like, and confirm. Returns null when
/// the customer closes the sheet. [offerBlock] adds «احظره كمان» for a student.
Future<ReportChoice?> showReportSheet(
  BuildContext context, {
  bool offerBlock = false,
}) => showModalBottomSheet<ReportChoice>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (_) => _ReportSheet(offerBlock: offerBlock),
);

/// «احظر»: asks once, then the caller blocks.
Future<bool> confirmBlock(BuildContext context, String nickname) async {
  final yes = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(tr(context, 'تحظر «$nickname»؟', 'Block “$nickname”?')),
      content: Text(
        tr(
          context,
          'ما عاد يظهرلك في لوحة الشرف ولا في التحديات. تقدر تلغي الحظر من الإعدادات.',
          'They will no longer appear on your leaderboard or in your challenges. '
              'You can unblock them in Settings.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(tr(context, 'إلغاء', 'Cancel')),
        ),
        FilledButton(
          key: const ValueKey('confirm-block'),
          onPressed: () => Navigator.pop(context, true),
          child: Text(tr(context, 'احظر', 'Block')),
        ),
      ],
    ),
  );
  return yes ?? false;
}

/// The confirmation shown once a report is sent.
void showReportSent(BuildContext context, String serverMessage) {
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      icon: const Icon(Icons.check_circle_outline_rounded),
      title: Text(tr(context, 'وصل البلاغ', 'Report sent')),
      content: Text(
        serverMessage.isNotEmpty
            ? serverMessage
            : tr(
                context,
                'شكرًا، نراجعوه خلال 24 ساعة.',
                'Thank you. We review every report within 24 hours.',
              ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr(context, 'تمام', 'OK')),
        ),
      ],
    ),
  );
}

class _ReportSheet extends StatefulWidget {
  const _ReportSheet({required this.offerBlock});

  final bool offerBlock;

  @override
  State<_ReportSheet> createState() => _ReportSheetState();
}

class _ReportSheetState extends State<_ReportSheet> {
  final _note = TextEditingController();
  String? _reason;
  bool _block = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reasons = <(String, String, String)>[
      ('sexual', 'محتوى جنسي أو تعري', 'Sexual content or nudity'),
      ('violence', 'عنف أو دم', 'Violence or gore'),
      ('hate', 'كراهية أو عنصرية', 'Hate or discrimination'),
      ('harassment', 'إساءة أو تنمر', 'Harassment or bullying'),
      ('self_harm', 'إيذاء النفس', 'Self-harm'),
      ('illegal', 'شي ممنوع أو خطير', 'Illegal or dangerous'),
      ('spam', 'إزعاج أو احتيال', 'Spam or scam'),
      ('other', 'سبب ثاني', 'Something else'),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        0,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr(context, 'بلّغ على المحتوى هذا', 'Report this content'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              tr(
                context,
                'البلاغ يوصل لفريق ChatFlex ونراجعوه خلال 24 ساعة.',
                'Reports go to the ChatFlex team and are reviewed within 24 hours.',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final (key, ar, en) in reasons)
                  ChoiceChip(
                    key: ValueKey('report-reason-$key'),
                    label: Text(tr(context, ar, en)),
                    selected: _reason == key,
                    onSelected: (_) => setState(() => _reason = key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('report-note'),
              controller: _note,
              minLines: 1,
              maxLines: 4,
              maxLength: 500,
              decoration: InputDecoration(
                hintText: tr(context, 'تفاصيل (اختياري)', 'Details (optional)'),
                border: const OutlineInputBorder(),
              ),
            ),
            if (widget.offerBlock)
              CheckboxListTile(
                key: const ValueKey('report-also-block'),
                value: _block,
                onChanged: (value) => setState(() => _block = value ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  tr(context, 'احظره كمان', 'Also block this person'),
                ),
              ),
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('report-send'),
              onPressed: _reason == null
                  ? null
                  : () => Navigator.pop(
                      context,
                      ReportChoice(
                        _reason!,
                        _note.text.trim().isEmpty ? null : _note.text.trim(),
                        block: _block,
                      ),
                    ),
              child: Text(tr(context, 'أرسل البلاغ', 'Send report')),
            ),
          ],
        ),
      ),
    );
  }
}
