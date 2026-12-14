import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'chat_reliability_test.dart' show FakeChatApi;

// A 1x1 PNG.
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, //
  0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
  0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
  0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00,
  0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

void main() {
  testWidgets('a photo from the camera goes with the question', (tester) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi();
    final asked = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          api: api,
          pickPhoto: (camera) async {
            asked.add(camera);
            return (bytes: _png, name: 'photo.png');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('إضافة مرفق').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('attach-camera')));
    await tester.pumpAndSettle();
    expect(asked, [true]);
    expect(find.byKey(const ValueKey('photo-preview')), findsOneWidget);

    // Sending with no words asks what is in the photo.
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.photos.single, _png);
    expect(find.text('شن تشوف في الصورة هذي؟'), findsWidgets);
    expect(find.byKey(const ValueKey('photo-preview')), findsNothing);
    expect(find.byType(Image), findsWidgets);
  });
  testWidgets('«صوّر وافهم» sends the kind of photo and a fitting question', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi();
    final asked = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          api: api,
          pickPhoto: (camera) async {
            asked.add(camera);
            return (bytes: _png, name: 'photo.png');
          },
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('starter-snap')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('snap-sheet')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('snap-invoice')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('snap-camera')));
    await tester.pumpAndSettle();
    expect(asked, [true]);
    expect(find.textContaining('فاتورة:'), findsOneWidget);

    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.photos.single, _png);
    expect(api.lenses.single, 'invoice');
    expect(find.textContaining('راجعلي الفاتورة'), findsWidgets);
  });
}
