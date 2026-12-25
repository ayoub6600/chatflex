import 'dart:io' show Platform;

import 'package:design_system/design_system.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../study/study_common.dart';

/// A short three-step welcome the first time ChatFlex opens on a phone:
/// talk or type, the «+» menu, and the chats panel. Shown once.
abstract final class FirstRunTour {
  static const _seenKey = 'chatflex_first_run_tour_v1';

  /// False under `flutter test`, so app-level tests aren't covered by it.
  static bool get automatic =>
      kIsWeb || !Platform.environment.containsKey('FLUTTER_TEST');

  /// Shows the tour if this phone has not seen it yet.
  static Future<void> maybeShow(BuildContext context) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_seenKey) == true || !context.mounted) return;
    await prefs.setBool(_seenKey, true);
    if (!context.mounted) return;
    await show(context);
  }

  static Future<void> show(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => const FirstRunTourSheet(),
  );
}

class FirstRunTourSheet extends StatefulWidget {
  const FirstRunTourSheet({super.key});

  @override
  State<FirstRunTourSheet> createState() => _FirstRunTourSheetState();
}

class _FirstRunTourSheetState extends State<FirstRunTourSheet> {
  final _pages = PageController();
  var _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final steps = [
      (
        null as IconData?,
        tr(context, 'أهلاً بيك في ChatFlex 🐙', 'Welcome to ChatFlex 🐙'),
        tr(
          context,
          'اكتب ولا احكي بالليبي زي ما تحكي مع صاحبك. اضغط على الأخطبوط وتولّي مكالمة صوتية.'
              .called,
          'Type or talk the way you talk to a friend. Tap the octopus for a voice chat.'
              .called,
        ),
      ),
      (
        Icons.add_circle_outline_rounded,
        tr(context, 'زر «+» فيه كل شي', 'The «+» button has it all'),
        tr(
          context,
          'صوّر حاجة ونفهمهالك، ارفع ملف، ابحث في النت، وادخل للدراسة وسوق اليوم والقصص.',
          'Snap something to understand it, send files, search the web, and open study, market and stories.',
        ),
      ),
      (
        Icons.menu_rounded,
        tr(context, 'محادثاتك مرتّبة', 'Your chats, tidy'),
        tr(
          context,
          'من القائمة الجانبية: ثبّت المهم، حط المحادثات في مجلدات، ابحث فيهم، وشوف محفظتك.',
          'From the side menu: pin what matters, sort chats into folders, search them, and see your wallet.',
        ),
      ),
    ];
    final last = _page == steps.length - 1;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 320,
              child: PageView(
                key: const ValueKey('tour-pages'),
                controller: _pages,
                onPageChanged: (page) => setState(() => _page = page),
                children: [
                  for (final (icon, title, body) in steps)
                    SingleChildScrollView(
                      child: Column(
                        children: [
                          const SizedBox(height: 8),
                          if (icon == null)
                            const OctopusCharacter(
                              mood: OctopusMood.speaking,
                              size: 120,
                            )
                          else
                            Container(
                              width: 104,
                              height: 104,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: ChatFlexColors.orange.withValues(
                                  alpha: .14,
                                ),
                              ),
                              child: Icon(
                                icon,
                                size: 52,
                                color: ChatFlexColors.orange,
                              ),
                            ),
                          const SizedBox(height: 22),
                          Text(
                            title,
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            body,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              height: 1.6,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < steps.length; i++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 220),
                    margin: const EdgeInsets.symmetric(horizontal: 3),
                    width: i == _page ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      color: i == _page
                          ? ChatFlexColors.orange
                          : scheme.onSurface.withValues(alpha: .18),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                if (!last)
                  TextButton(
                    key: const ValueKey('tour-skip'),
                    onPressed: () => Navigator.pop(context),
                    child: Text(tr(context, 'تخطّى', 'Skip')),
                  ),
                const Spacer(),
                FilledButton(
                  key: const ValueKey('tour-next'),
                  onPressed: () {
                    if (last) {
                      Navigator.pop(context);
                    } else {
                      _pages.nextPage(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeOutCubic,
                      );
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text(
                      last
                          ? tr(context, 'يلا نبدوا', "Let's start")
                          : tr(context, 'التالي', 'Next'),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
