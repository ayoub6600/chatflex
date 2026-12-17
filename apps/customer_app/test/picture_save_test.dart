import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:chatflex_customer/src/features/chat/picture_save.dart';
import 'package:design_system/design_system.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: ChatFlexLocalizations.localizationsDelegates,
  supportedLocales: ChatFlexLocalizations.supportedLocales,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

const _reply =
    'هذي رسمتك قدام المصحة 👨‍⚕️\n\n![صورة من ChatFlex](https://a.example/pictures/abc.jpg)\n[[DREW:42:a dentist in a white coat in front of a clinic]]';

final _picture = find.descendant(
  of: find.byKey(const ValueKey('shown-picture')),
  matching: find.byType(ClipRRect),
);

void main() {
  test('copy, read aloud and share use the Arabic words only', () {
    expect(MessageBubble.readable(_reply), 'هذي رسمتك قدام المصحة 👨‍⚕️');
    expect(MessageBubble.pictureUrls(_reply), [
      Uri.parse('https://a.example/pictures/abc.jpg'),
    ]);
  });

  test('saved pictures keep their own file type', () {
    final name = PictureSaver.fileName(
      Uri.parse('https://a.example/pictures/abc.png'),
      0,
    );
    expect(name, startsWith('ChatFlex-'));
    expect(name, endsWith('.png'));
  });

  testWidgets('long press on a drawing saves the original picture', (
    tester,
  ) async {
    final original = Uint8List.fromList(List.filled(2048, 7));
    Uint8List? saved;
    PictureSaver.instance = PictureSaver(
      fetch: (url) async => original,
      gallery: (bytes, name) async {
        saved = bytes;
        return true;
      },
      share: (files, text, origin) async => fail('should go to the gallery'),
    );
    addTearDown(() => PictureSaver.instance = PictureSaver());

    await tester.pumpWidget(
      _app(const MessageBubble(fromUser: false, text: _reply)),
    );
    await tester.longPress(_picture);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('picture-save')));
    await tester.pumpAndSettle();

    expect(saved, original);
    expect(find.text('انحفظت في الاستوديو ✅'), findsOneWidget);
  });

  testWidgets('sharing a picture sends the file, not a link or English', (
    tester,
  ) async {
    final original = Uint8List.fromList(List.filled(2048, 9));
    List<Uint8List>? sent;
    PictureSaver.instance = PictureSaver(
      fetch: (url) async => original,
      gallery: (bytes, name) async => false,
      share: (files, text, origin) async {
        sent = [for (final f in files) await f.readAsBytes()];
      },
    );
    addTearDown(() => PictureSaver.instance = PictureSaver());

    await tester.pumpWidget(
      _app(const MessageBubble(fromUser: false, text: _reply)),
    );
    await tester.tap(_picture);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('picture-viewer-share')));
    await tester.pumpAndSettle();

    expect(sent, [original]);
  });
}
