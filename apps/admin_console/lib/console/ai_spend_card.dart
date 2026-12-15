import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'console_api.dart';
import 'console_text.dart';
import 'widgets.dart';

/// «استهلاك الذكاء»: DeepSeek wallet and spend, Nano Banana pictures, and a top-up warning.
class AiSpendCard extends StatefulWidget {
  const AiSpendCard({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<AiSpendCard> createState() => _AiSpendCardState();
}

class _AiSpendCardState extends State<AiSpendCard> {
  late Future<Json> _data = widget.api.spend();

  void _refresh() =>
      setState(() => _data = widget.api.spend(fresh: true));

  @override
  Widget build(BuildContext context) {
    final ar = context.tx.ar;
    String t(String arabic, String english) => ar ? arabic : english;
    return SectionCard(
      title: t('استهلاك الذكاء والمحافظ', 'AI usage & wallets'),
      trailing: IconButton(
        tooltip: context.tx.refresh,
        onPressed: _refresh,
        icon: const Icon(Icons.refresh, size: 20),
      ),
      child: Loader<Json>(
        future: _data,
        onRetry: _refresh,
        builder: (context, data) => _body(context, data, t),
      ),
    );
  }

  Widget _body(
    BuildContext context,
    Json data,
    String Function(String, String) t,
  ) {
    final ds = data['deepseek'] as Json;
    final img = data['images'] as Json;
    final balance = ds['balance'] as Json?;
    final daysLeft = ds['days_left'] as num?;
    final others = (data['others'] as List).cast<Map>();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ds['needs_top_up'] == true)
          _Alert(
            text: t(
              'رصيد DeepSeek قليل، اشحن المحفظة قريب باش الردود ما توقفش.',
              'DeepSeek balance is low. Top up soon so replies keep working.',
            ),
            link: ds['top_up_url'] as String,
          ),
        if (img['over_budget'] == true)
          _Alert(
            text: t(
              'صور نانو بنانا قربت توصل الميزانية الشهرية.',
              'Nano Banana pictures are close to the monthly budget.',
            ),
            link: img['billing_url'] as String,
          ),
        ResponsiveGrid(
          children: [
            StatCard(
              icon: Icons.account_balance_wallet_outlined,
              label: t('محفظة DeepSeek', 'DeepSeek wallet'),
              value: balance == null
                  ? (ds['configured'] == true ? '—' : t('غير موصول', 'Not set'))
                  : _usd(balance['total']),
              note: daysLeft == null
                  ? t('ما فيش استهلاك هالأسبوع', 'No spend this week')
                  : t(
                      'تكفي تقريبًا $daysLeft يوم بنفس الاستهلاك',
                      'About $daysLeft days left at this pace',
                    ),
              highlight: ds['needs_top_up'] == true,
            ),
            StatCard(
              icon: Icons.bolt_outlined,
              label: t('صرف DeepSeek اليوم', 'DeepSeek spend today'),
              value: _usd(ds['today_usd']),
              note: t(
                '${formatNumber(asInt(ds['requests_today']))} طلب · الأسبوع ${_usd(ds['week_usd'])} · الشهر ${_usd(ds['month_usd'])}',
                '${formatNumber(asInt(ds['requests_today']))} requests · week ${_usd(ds['week_usd'])} · month ${_usd(ds['month_usd'])}',
              ),
            ),
            StatCard(
              icon: Icons.image_outlined,
              label: t('صور نانو بنانا', 'Nano Banana pictures'),
              value: img['gemini_enabled'] == true
                  ? formatNumber(asInt(img['gemini_month']))
                  : t('مطفي', 'Off'),
              note: t(
                'الشهر ${_usd(img['gemini_month_usd'])} · اليوم ${asInt(img['gemini_today'])} صورة${img['budget_usd'] == null ? '' : ' · الميزانية ${_usd(img['budget_usd'])}'}',
                'month ${_usd(img['gemini_month_usd'])} · today ${asInt(img['gemini_today'])}${img['budget_usd'] == null ? '' : ' · budget ${_usd(img['budget_usd'])}'}',
              ),
              highlight: img['over_budget'] == true,
            ),
            StatCard(
              icon: Icons.brush_outlined,
              label: t('صور Pollinations (مجاني)', 'Pollinations (free)'),
              value: formatNumber(asInt(img['pollinations_month'])),
              note: t(
                'اليوم ${asInt(img['pollinations_today'])}',
                'today ${asInt(img['pollinations_today'])}',
              ),
            ),
          ],
        ),
        if (others.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final row in others)
                Pill(
                  '${context.tx.providerName(row['provider'] as String?)}: ${formatNumber(asInt(row['requests']))} · ${_usd(row['usd'])}',
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        _Links(
          t: t,
          topUp: ds['top_up_url'] as String,
          billing: img['billing_url'] as String,
        ),
        const SizedBox(height: 4),
        Text(
          t(
            'التكلفة تقديرية من أسعار المزودين. نانو بنانا يندفع حسب الاستهلاك من حساب جوجل (بدون اشتراك)، وجوجل ما يعطيش رصيد، فنعرضوا اللي صرفناه.',
            'Costs are estimates from published prices. Nano Banana is pay-as-you-go on the Google account; Google has no balance API, so this shows our own spend.',
          ),
          style: TextStyle(
            fontSize: 11,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

String _usd(Object? value) {
  final amount = (value as num?)?.toDouble() ?? 0;
  return '\$${amount < 10 ? amount.toStringAsFixed(amount < 1 && amount > 0 ? 3 : 2) : amount.toStringAsFixed(0)}';
}

class _Alert extends StatelessWidget {
  const _Alert({required this.text, required this.link});
  final String text;
  final String link;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    color: ChatFlexColors.orange.withValues(alpha: .12),
    child: ListTile(
      leading: const Icon(
        Icons.warning_amber_rounded,
        color: ChatFlexColors.orangeStrong,
      ),
      title: Text(text, style: const TextStyle(fontSize: 13)),
      subtitle: SelectableText(link, style: const TextStyle(fontSize: 12)),
    ),
  );
}

class _Links extends StatelessWidget {
  const _Links({required this.t, required this.topUp, required this.billing});
  final String Function(String, String) t;
  final String topUp;
  final String billing;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SelectableText(
        '${t('شحن DeepSeek', 'Top up DeepSeek')}: $topUp',
        style: const TextStyle(fontSize: 12),
      ),
      SelectableText(
        '${t('فاتورة جوجل (نانو بنانا)', 'Google billing (Nano Banana)')}: $billing',
        style: const TextStyle(fontSize: 12),
      ),
    ],
  );
}
