import 'package:flutter/material.dart';

class UsageSheet extends StatefulWidget {
  const UsageSheet({super.key, this.usage, this.reload});
  final Future<Map<String, dynamic>>? usage;
  final Future<Map<String, dynamic>> Function()? reload;

  @override
  State<UsageSheet> createState() => _UsageSheetState();
}

class _UsageSheetState extends State<UsageSheet> {
  late Future<Map<String, dynamic>>? _usage = widget.usage;

  String _period(BuildContext context, Map<String, dynamic>? data) {
    final start = DateTime.tryParse(data?['period_start'] as String? ?? '');
    final end = DateTime.tryParse(data?['period_end'] as String? ?? '');
    if (start == null || end == null) return 'الأسبوع الحالي بتوقيت UTC';
    final dates = MaterialLocalizations.of(context);
    return '${dates.formatCompactDate(start)} — ${dates.formatCompactDate(end.subtract(const Duration(days: 1)))} · UTC';
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return FutureBuilder<Map<String, dynamic>>(
      future: _usage,
      builder: (context, snapshot) {
        final data = snapshot.data;
        return SafeArea(
          child: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'استخدامك',
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                      ),
                      if (widget.reload != null)
                        IconButton(
                          tooltip: 'تحديث الاستخدام',
                          onPressed:
                              snapshot.connectionState ==
                                  ConnectionState.waiting
                              ? null
                              : () => setState(() {
                                  _usage = widget.reload!();
                                }),
                          icon: const Icon(Icons.refresh),
                        ),
                    ],
                  ),
                  Text(
                    _period(context, data),
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'عدد الردود المحفوظة، والتوكنات المتاحة من المزوّد.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 24),
                  if (_usage == null)
                    const Text('سجّل الدخول لعرض استخدامك.')
                  else if (snapshot.hasError)
                    const Text(
                      'تعذّر تحميل الاستخدام. تحقق من الاتصال واضغط تحديث.',
                    )
                  else if (!snapshot.hasData)
                    const LinearProgressIndicator(),
                  Center(
                    child: Semantics(
                      label: data == null
                          ? 'بيانات الاستخدام غير متاحة'
                          : '${data['completed_replies']} رد محفوظ هذا الأسبوع',
                      child: SizedBox(
                        width: 112,
                        height: 112,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    width: 8,
                                    color: scheme.outline.withValues(
                                      alpha: .18,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Text(
                              data == null
                                  ? '—'
                                  : '${data['completed_replies']}',
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.today_outlined),
                    title: const Text('الردود المحفوظة هذا الأسبوع'),
                    trailing: Text(
                      data == null
                          ? 'غير متاح بعد'
                          : '${data['completed_replies']}',
                    ),
                  ),
                  if (data != null)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.data_usage),
                      title: const Text('توكنات أبلغ عنها المزوّد'),
                      subtitle: Text(
                        'من ${data['measured_replies']} ردود فقط؛ ليست كشف فاتورة أو نسبة من خطة.',
                      ),
                      trailing: Text(
                        data['input_tokens'] == null
                            ? 'غير متاحة'
                            : '${(data['input_tokens'] as int) + (data['output_tokens'] as int)}',
                      ),
                    ),
                  if (data != null && data['input_tokens'] != null)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Chip(label: Text('إدخال: ${data['input_tokens']}')),
                          Chip(label: Text('إخراج: ${data['output_tokens']}')),
                        ],
                      ),
                    ),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.calendar_month_outlined),
                    title: Text('حد الخطة'),
                    trailing: Text('غير متاح بعد'),
                  ),
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.credit_card_outlined),
                    title: const Text('الباقات وطرق الدفع'),
                    subtitle: const Text(
                      'قيد التجهيز، لا توجد عمليات دفع متاحة الآن',
                    ),
                    trailing: Icon(
                      Icons.lock_outline,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
