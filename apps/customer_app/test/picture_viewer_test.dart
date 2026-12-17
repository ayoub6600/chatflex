import 'package:api_client/api_client.dart';
import 'package:chatflex_customer/src/features/chat/drawing_card.dart';
import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:chatflex_customer/src/features/chat/picture_viewer.dart';
import 'package:chatflex_customer/src/features/chat/pictures.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: ChatFlexLocalizations.localizationsDelegates,
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

final _a = 'a' * 40;
final _b = 'b' * 40;
final _drawn =
    'هذي رسمتك 🎨\n\n![صورة من ChatFlex](https://x.test/api/v1/pictures/$_a.jpg)\n[[DREW:42:a red car]]';
final _four = [
  for (final n in ['a', 'b', 'c', 'd'])
    '![صورة من ChatFlex](https://x.test/api/v1/pictures/${n * 40}.jpg)',
].join('\n\n');

class _Album extends ChatFlexApiClient {
  _Album() : super(baseUrl: 'https://x.test');

  @override
  Future<List<Map<String, dynamic>>> album() async => [
    {
      'url': 'https://x.test/api/v1/pictures/$_a.jpg',
      'title': 'صورة من ChatFlex',
      'drawn': true,
      'ad': false,
      'prompt': 'a red car by the sea',
      'text': 'هذي رسمتك',
    },
    {
      'url': 'https://x.test/api/v1/pictures/$_b.jpg',
      'title': 'AD::تخفيضات::20%',
      'drawn': true,
      'ad': true,
      'prompt': 'sneakers',
      'text': '',
    },
    {
      'url': 'https://upload.wikimedia.org/c.jpg',
      'title': 'Leptis Magna',
      'drawn': false,
      'ad': false,
      'prompt': '',
      'text': 'هذي لبدة',
    },
  ];
}

void main() {
  test('only our own drawn pictures get the buttons', () {
    expect(
      isDrawnPicture(Uri.parse('https://x.test/api/v1/pictures/$_a.jpg')),
      isTrue,
    );
    expect(
      isDrawnPicture(Uri.parse('https://upload.wikimedia.org/c.jpg')),
      isFalse,
    );
  });

  test('the drawing card says what stage it is at', () {
    expect(DrawingCardStage.of(3), 'نفهم طلبك… 🧠');
    expect(DrawingCardStage.of(50), 'نلوّن ونضبط الضوء… 🎨');
    expect(DrawingCardStage.of(100), 'جاهزة! 🎉');
  });

  testWidgets('buttons under a drawn picture reach the chat', (tester) async {
    final pressed = <(Uri, PictureAction)>[];
    await tester.pumpWidget(
      _app(
        PictureActionsScope(
          onAction: (url, action) => pressed.add((url, action)),
          child: MessageBubble(fromUser: false, text: _drawn),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('picture-hd')));
    expect(pressed.single.$2, PictureAction.hd);
    expect(pressed.single.$1.pathSegments.last, '$_a.jpg');
  });

  testWidgets('no buttons outside a chat', (tester) async {
    await tester.pumpWidget(_app(MessageBubble(fromUser: false, text: _drawn)));
    expect(find.byKey(const ValueKey('picture-hd')), findsNothing);
  });

  testWidgets('four options open in a viewer you swipe, with the buttons', (
    tester,
  ) async {
    final pressed = <(Uri, PictureAction)>[];
    await tester.pumpWidget(
      _app(
        PictureActionsScope(
          onAction: (url, action) => pressed.add((url, action)),
          child: MessageBubble(fromUser: false, text: _four),
        ),
      ),
    );
    expect(find.textContaining('اضغط على اللي عجبتك'), findsOneWidget);
    await tester.tap(find.text('2'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picture-viewer')), findsOneWidget);
    expect(find.text('2 / 4'), findsOneWidget);

    await tester.drag(find.byType(PageView), const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(find.text('3 / 4'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('picture-viewer-bg')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picture-viewer')), findsNothing);
    expect(pressed.single.$2, PictureAction.bg);
    expect(pressed.single.$1.pathSegments.last, '${'c' * 40}.jpg');
  });

  testWidgets('dragging the picture down closes the viewer', (tester) async {
    await tester.pumpWidget(_app(MessageBubble(fromUser: false, text: _drawn)));
    await tester.tap(find.byKey(const ValueKey('shown-picture')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picture-viewer-hd')), findsNothing);
    await tester.drag(find.byType(PageView), const Offset(0, 300));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('picture-viewer')), findsNothing);
  });

  testWidgets('the album is searched and filtered', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: ChatFlexLocalizations.localizationsDelegates,
        supportedLocales: ChatFlexLocalizations.supportedLocales,
        home: AlbumPage(api: _Album()),
      ),
    );
    await tester.pumpAndSettle();
    Finder tiles() => find.descendant(
      of: find.byType(GridView).hitTestable().evaluate().isEmpty
          ? find.byType(CustomScrollView)
          : find.byType(GridView),
      matching: find.byType(Image),
    );
    expect(tiles(), findsNWidgets(3));
    await tester.enterText(find.byKey(const ValueKey('album-search')), 'car');
    await tester.pump();
    expect(tiles(), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('album-search')), '');
    await tester.tap(find.byKey(const ValueKey('album-web')));
    await tester.pump();
    expect(tiles(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('album-ads')));
    await tester.pump();
    expect(tiles(), findsOneWidget);
    expect(find.text('إعلانات · 1'), findsOneWidget);
  });
}
