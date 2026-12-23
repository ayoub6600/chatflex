import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';

import 'console_api.dart';
import 'console_text.dart';
import 'widgets.dart';

/// «المصاريف»: DeepSeek wallet and usage, and what each picture service drew and cost.
class SpendCard extends StatefulWidget {
  const SpendCard({super.key, required this.api});
  final ConsoleApi api;

  @override
  State<SpendCard> createState() => _SpendCardState();
}

class _SpendCardState extends State<SpendCard> {
  late Future<Json> _data = widget.api.spend();

  void _reload() => setState(() {
    _data = widget.api.spend();
  });

  @override
  Widget build(BuildContext context) {
    final ar = context.tx.ar;
    String t(String arabic, String english) => ar ? arabic : english;
    return SectionCard(
      title: t('المصاريف والرصيد', 'Spend & balance'),
      trailing: IconButton(
        onPressed: _reload,
        icon: const Icon(Icons.refresh, size: 20),
        tooltip: context.tx.refresh,
      ),
      child: Loader<Json>(
        future: _data,
        onRetry: _reload,
        builder: (context, data) {
          final deepseek = (data['deepseek'] as Map).cast<String, dynamic>();
          final images = (data['images'] as Map).cast<String, dynamic>();
          final today = (deepseek['today'] as Map).cast<String, dynamic>();
          final month = (deepseek['month'] as Map).cast<String, dynamic>();
          final balance = deepseek['balance_usd'] as num?;
          final days = deepseek['days_left'] as num?;
          final advice = deepseek['advice'] as String?;
          final budget = images['gemini_budget_usd'] as num?;
          final cloudflare = (images['cloudflare'] as Map?)
              ?.cast<String, dynamic>();
          final falToday = (images['nano_libo_fal'] as Map?)
              ?.cast<String, dynamic>();
          num asNum(Object? value) => (value as num?) ?? 0;
          final providers = (images['providers'] as List).cast<Map>().map(
            (e) => e.cast<String, dynamic>(),
          );
          String usd(Object? value) =>
              '\$${((value as num?) ?? 0).toStringAsFixed(2)}';
          String name(String id) => switch (id) {
            'nano_libo' => t('نانو ليبو (موديلنا)', 'Nano Libo (ours)'),
            'cloudflare' => t(
              'Cloudflare (مجاني للحد)',
              'Cloudflare (free to limit)',
            ),
            'nano_libo_fal' => t('نانو ليبو على fal', 'Nano Libo on fal'),
            'nano_libo_eval' => t(
              'تقييم نسخ نانو ليبو',
              'Nano Libo blind tests',
            ),
            'gemini' => t('نانو بنانا (جوجل)', 'Nano Banana (Google)'),
            _ => t('Pollinations (مجاني)', 'Pollinations (free)'),
          };
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'DeepSeek',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              InfoRow(
                t('الرصيد في المحفظة', 'Wallet balance'),
                Text(
                  balance == null
                      ? t(
                          'ما قدرناش نقراه (المفتاح ناقص أو الخدمة ما ردتش)',
                          'Unavailable (no key or no answer)',
                        )
                      : usd(balance),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              InfoRow(
                t('هل نزيدوا فلوس؟', 'Top up?'),
                _advice(
                  advice == 'top_up'
                      ? t('إي، زيد فلوس توا', 'Yes, top up now')
                      : advice == 'ok'
                      ? t('لا، الرصيد كافي', 'No, balance is enough')
                      : '—',
                  advice == 'top_up',
                  advice == 'ok',
                ),
              ),
              InfoRow(
                t('يكفي تقريبا', 'Lasts about'),
                Text(
                  days == null
                      ? '—'
                      : t('${days.toInt()} يوم', '${days.toInt()} days'),
                ),
              ),
              InfoRow(
                t('اليوم', 'Today'),
                Text(
                  '${formatNumber(asInt(today['replies']))} ${t('رد', 'replies')} · ${formatNumber(asInt(today['tokens']))} ${t('توكن', 'tokens')} · ~${usd(today['usd'])}',
                ),
              ),
              InfoRow(
                t('آخر 30 يوم', 'Last 30 days'),
                Text(
                  '${formatNumber(asInt(month['replies']))} ${t('رد', 'replies')} · ${formatNumber(asInt(month['tokens']))} ${t('توكن', 'tokens')} · ~${usd(month['usd'])}',
                ),
              ),
              InfoRow(
                t('الشحن', 'Top up at'),
                SelectableText('${deepseek['top_up_url']}'),
              ),
              const Divider(height: 28),
              Text(
                t('رسم الصور (هذا الشهر)', 'Pictures (this month)'),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              for (final p in providers)
                InfoRow(
                  name('${p['provider']}'),
                  Text(
                    p['ready'] == true
                        ? '${formatNumber(asInt(p['month']))} ${t('صورة', 'pictures')} (${t('اليوم', 'today')} ${formatNumber(asInt(p['today']))}) · ${usd(p['month_usd'])}'
                        : t('مش مفعّل', 'Not set up'),
                  ),
                ),
              if (cloudflare != null)
                InfoRow(
                  t('Cloudflare اليوم', 'Cloudflare today'),
                  _advice(
                    '${formatNumber(asInt(cloudflare['today']))} / ${formatNumber(asInt(cloudflare['daily_limit']))}${cloudflare['stopped'] == true ? t(' · واقف لبكرة (الحد المجاني خلص)', ' · stopped until tomorrow (free allowance used)') : ''}',
                    cloudflare['stopped'] == true,
                    false,
                  ),
                ),
              if (falToday != null && asNum(falToday['daily_usd']) > 0)
                InfoRow(
                  t('fal اليوم', 'fal today'),
                  _advice(
                    '${usd(falToday['spent_usd'])} / ${usd(falToday['daily_usd'])}${falToday['stopped'] == true ? t(' · واقف لبكرة', ' · stopped until tomorrow') : ''}',
                    falToday['stopped'] == true,
                    false,
                  ),
                ),
              InfoRow(
                t('نانو بنانا', 'Nano Banana'),
                _advice(
                  images['gemini_advice'] == 'near_budget'
                      ? t(
                          'قربت توصل الحد الشهري ${usd(budget)}',
                          'Near the monthly ceiling ${usd(budget)}',
                        )
                      : t(
                          'بالدفع على كل صورة، ما فيش محفظة تتشحن${budget == null ? '' : ' · الحد ${usd(budget)}'}',
                          'Billed per picture, no wallet to top up${budget == null ? '' : ' · ceiling ${usd(budget)}'}',
                        ),
                  images['gemini_advice'] == 'near_budget',
                  false,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _advice(String text, bool warn, bool good) => Text(
    text,
    style: TextStyle(
      fontWeight: FontWeight.w700,
      color: warn
          ? ChatFlexColors.orangeStrong
          : good
          ? Colors.green.shade700
          : null,
    ),
  );
}
