import 'dart:typed_data';

import 'package:chatflex_customer/src/features/stories/story_page.dart';
import 'package:chatflex_customer/src/features/voice/natural_voice.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Playback implements SpeechPlayback {
  final played = <int>[];
  @override
  double get mouth => 0;
  @override
  Future<void> play(Uint8List audio, void Function() onStarted) async {
    played.add(audio.first);
    onStarted();
  }

  @override
  Future<void> stop() async {}
  @override
  Future<void> dispose() async {}
}

Future<void> _tall(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _app(Widget home) => MaterialApp(
  locale: const Locale('ar'),
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  localizationsDelegates: const [
    ChatFlexLocalizations.delegate,
    ...GlobalMaterialLocalizations.delegates,
  ],
  home: home,
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the request names the child, age and theme in Arabic', () {
    final request = storyRequest(
      name: ' سارة ',
      age: StoryAge.small,
      theme: StoryTheme.space,
      lesson: 'تسمع كلام أمها',
    );
    expect(request, contains('«سارة»'));
    expect(request, contains('من 3 لـ 5 سنين'));
    expect(request, contains('الفضاء'));
    expect(request, contains('تسمع كلام أمها'));
  });

  testWidgets('writes the story then plays every part in order', (
    tester,
  ) async {
    final playback = _Playback();
    String? asked;
    String? title;
    final fetched = <int>[];
    await _tall(tester);
    await tester.pumpWidget(
      _app(
        StoryPage(
          playback: playback,
          write: (t, request, onText) async {
            title = t;
            asked = request;
            onText('كان يا ما كان');
            return (
              conversation: 7,
              message: 9,
              text: 'سارة والنجمة\nكان يا ما كان',
            );
          },
          speech: (conversation, message, part) async {
            fetched.add(part);
            return (audio: Uint8List.fromList([part + 1, 0]), parts: 3);
          },
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('story-tell')));
    await tester.pump();
    expect(find.text('اكتب اسم الطفل الأول'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('story-name')), 'سارة');
    await tester.tap(find.byKey(const ValueKey('story-theme-sea')));
    await tester.tap(find.byKey(const ValueKey('story-tell')));
    await tester.pumpAndSettle();
    expect(title, 'قصة سارة');
    expect(asked, contains('البحر'));
    expect(find.textContaining('سارة والنجمة'), findsOneWidget);
    expect(fetched, [0, 1, 2]);
    expect(playback.played, [1, 2, 3]);
    expect(find.byKey(const ValueKey('story-another')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('falls back to the phone voice when the natural voice fails', (
    tester,
  ) async {
    String? spoken;
    await _tall(tester);
    await tester.pumpWidget(
      _app(
        StoryPage(
          playback: _Playback(),
          phoneVoice: (text) async => spoken = text,
          write: (t, request, onText) async =>
              (conversation: 1, message: 2, text: 'قصة قصيرة.'),
          speech: (conversation, message, part) async =>
              throw StateError('unavailable'),
        ),
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('story-name')), 'علي');
    await tester.tap(find.byKey(const ValueKey('story-tell')));
    await tester.pumpAndSettle();
    expect(spoken, 'قصة قصيرة.');
  });
}
