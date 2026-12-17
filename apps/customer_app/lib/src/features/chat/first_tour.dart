import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A new customer's first visit: three short cards on what ChatFlex can do,
/// each with a ready request to try. Shown once per phone.
class FirstTour extends StatefulWidget {
  const FirstTour({super.key, required this.onTry});

  /// Puts the chosen example in the message box.
  final ValueChanged<String> onTry;

  static const _seenKey = 'first_tour_seen_v1';

  /// Whether this phone has not seen the tour yet.
  static Future<bool> due() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_seenKey) != true;
    } catch (_) {
      return false;
    }
  }

  static Future<void> show(
    BuildContext context, {
    required ValueChanged<String> onTry,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_seenKey, true);
    } catch (_) {}
    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => FirstTour(
        onTry: (text) {
          Navigator.pop(sheet);
          onTry(text);
        },
      ),
    );
  }

  @override
  State<FirstTour> createState() => _FirstTourState();
}

typedef _Step = ({String emoji, String title, String body, String example});

class _FirstTourState extends State<FirstTour> {
  static const List<_Step> _steps = [
    (
      emoji: '💬',
      title: 'احكي معاه بالليبي',
      body:
          'اسأل على أي حاجة كيف تحكي مع صاحبك: شغل، قراية، طبخ، فلوس. '
          'تقدر تحكي بصوتك من زر الميكروفون.',
      example: 'شن نطيب اليوم على الغدا؟',
    ),
    (
      emoji: '🎨',
      title: 'يرسملك ويصمملك صور',
      body:
          'قوله «ارسملي…» وتطلعلك صورة، أو 4 اختيارات. بعدها تقدر تكبّرها، '
          'تفرّغ خلفيتها، أو تعدّلها بالكلام.',
      example: 'ارسملي فنجان شاهي ليبي بالرغوة قدام البحر',
    ),
    (
      emoji: '📸',
      title: 'صوّر وهو يفهم',
      body:
          'صوّر فاتورة، دواء، ورقة امتحان أو منتج، ويشرحهولك. '
          'ويصنعلك ملفات PDF وباوربوينت من الشات.',
      example: 'ديرلي باوربوينت على تاريخ لبدة في 5 شرائح',
    ),
  ];

  final _pages = PageController();
  int _index = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = _index == _steps.length - 1;
    final step = _steps[_index];
    return SafeArea(
      child: Padding(
        key: const ValueKey('first-tour'),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 230,
              child: PageView(
                controller: _pages,
                onPageChanged: (index) => setState(() => _index = index),
                children: [
                  for (final step in _steps)
                    Column(
                      children: [
                        Text(step.emoji, style: const TextStyle(fontSize: 54)),
                        const SizedBox(height: 12),
                        Text(
                          step.title,
                          textAlign: TextAlign.center,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          step.body,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            height: 1.6,
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < _steps.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _index ? 20 : 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: i == _index
                          ? ChatFlexColors.orange
                          : scheme.onSurface.withValues(alpha: .2),
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const ValueKey('first-tour-try'),
              onPressed: () => widget.onTry(step.example),
              icon: const Icon(Icons.bolt_rounded),
              label: Text('جرّب: «${step.example}»', maxLines: 1),
            ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: const ValueKey('first-tour-next'),
                style: FilledButton.styleFrom(
                  backgroundColor: ChatFlexColors.orange,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                onPressed: () => last
                    ? Navigator.of(context).maybePop()
                    : _pages.nextPage(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                      ),
                child: Text(last ? 'يلا نبدوا 🚀' : 'التالي'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
