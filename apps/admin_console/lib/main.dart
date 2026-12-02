import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

void main() => runApp(const ChatFlexAdminApp());

class ChatFlexAdminApp extends StatelessWidget {
  const ChatFlexAdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'ChatFlex Admin',
    debugShowCheckedModeBanner: false,
    locale: const Locale('ar', 'LY'),
    supportedLocales: const [Locale('ar', 'LY'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    theme: ChatFlexTheme.light(),
    darkTheme: ChatFlexTheme.dark(),
    home: const AdminDashboard(),
  );
}

class AdminDashboard extends StatelessWidget {
  const AdminDashboard({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Row(
        children: [
          ChatFlexMark(size: 38),
          SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'لوحة المالك',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              Text('بيانات عرض مترابطة', style: TextStyle(fontSize: 10)),
            ],
          ),
        ],
      ),
      actions: const [
        Chip(label: Text('ليبيا · مفعّل')),
        SizedBox(width: 16),
      ],
    ),
    body: LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 1000
            ? 4
            : constraints.maxWidth >= 650
            ? 2
            : 1;
        return ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              'نظرة عامة',
              style: Theme.of(context).textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              'الأرقام تجريبية إلى أن يرتبط أول مسار كامل.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            GridView.count(
              crossAxisCount: columns,
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              childAspectRatio: columns == 1 ? 3 : 1.7,
              children: const [
                _Metric(label: 'جرّبوا', value: '124', note: '+18%'),
                _Metric(
                  label: 'اشتروا أول باقة',
                  value: '31',
                  note: '25% تحويل',
                ),
                _Metric(
                  label: 'الإيراد المحلي',
                  value: '279 د.ل',
                  note: 'هذا الشهر',
                ),
                _Metric(
                  label: 'هامش المساهمة',
                  value: '32%',
                  note: 'بعد المتغيرات',
                ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: const [
                _AdminAction(
                  icon: Icons.calculate_outlined,
                  title: 'حاسبة التسعير',
                  subtitle: 'السعر، الصرف، الرسوم والهامش',
                ),
                _AdminAction(
                  icon: Icons.smart_toy_outlined,
                  title: 'كتالوج الموديلات',
                  subtitle: 'القدرات والأسعار والتوافر',
                ),
                _AdminAction(
                  icon: Icons.receipt_long_outlined,
                  title: 'العمليات',
                  subtitle: 'الدفع، الطلبات، الخصم والتسوية',
                ),
                _AdminAction(
                  icon: Icons.public_outlined,
                  title: 'الأسواق',
                  subtitle: 'ليبيا مفعلة، مصر وتونس مسودات',
                ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.note});
  final String label;
  final String value;
  final String note;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            label,
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 7),
          Text(
            value,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
          ),
          Text(
            note,
            style: const TextStyle(
              color: ChatFlexColors.orangeStrong,
              fontSize: 12,
            ),
          ),
        ],
      ),
    ),
  );
}

class _AdminAction extends StatelessWidget {
  const _AdminAction({
    required this.icon,
    required this.title,
    required this.subtitle,
  });
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 280,
    child: Card(
      child: ListTile(
        leading: Icon(icon, color: ChatFlexColors.orangeStrong),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_left_rounded),
      ),
    ),
  );
}
