import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/chat/image_paste.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

import 'chat_reliability_test.dart' show FakeChatApi;

const _channel = MethodChannel('chatflex/image_paste');
final _jpeg = img.encodeJpg(img.Image(width: 8, height: 8));

/// What the phone's side sends when the customer pastes.
Future<void> _native(WidgetTester tester, String method, [Object? value]) =>
    tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall(method, value)),
      (_) {},
    );

Future<FakeChatApi> _open(WidgetTester tester, {bool signedIn = true}) async {
  FlutterSecureStorage.setMockInitialValues(
    signedIn ? {'chatflex_session': 'test'} : {},
  );
  addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
  tester.view.physicalSize = const Size(1200, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = FakeChatApi();
  await tester.pumpWidget(
    MaterialApp(
      home: ChatScreen(api: api, imagePaste: ImagePaste(supported: true)),
    ),
  );
  await tester.pumpAndSettle();
  return api;
}

void main() {
  final preview = find.byKey(const ValueKey('photo-preview'));
  final loading = find.byKey(const ValueKey('photo-loading'));

  testWidgets('a pasted picture loads in the box and goes without words', (
    tester,
  ) async {
    final api = await _open(tester);
    await _native(tester, 'pasting');
    await tester.pump(const Duration(milliseconds: 100));
    expect(loading, findsOneWidget);

    await _native(tester, 'pasted', _jpeg);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(loading, findsNothing);
    expect(preview, findsOneWidget);
    // Nothing goes until the customer sends it.
    expect(api.photos, isEmpty);

    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.photos.single, _jpeg);
    expect(preview, findsNothing);
  });

  testWidgets('send during loading waits for the picture and keeps the words', (
    tester,
  ) async {
    final api = await _open(tester);
    await tester.enterText(
      find.byKey(const ValueKey('composer')),
      'شن المكتوب هنا؟',
    );
    await _native(tester, 'pasting');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pump(const Duration(milliseconds: 50));
    expect(api.photos, isEmpty);

    await _native(tester, 'pasted', _jpeg);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.photos.single, _jpeg);
    expect(find.text('شن المكتوب هنا؟'), findsWidgets);
  });

  testWidgets('× while loading drops the picture, even when it arrives', (
    tester,
  ) async {
    await _open(tester);
    await _native(tester, 'pasting');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const ValueKey('photo-remove')));
    await _native(tester, 'pasted', _jpeg);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(preview, findsNothing);
  });

  testWidgets('a picture that fails says so and leaves the box clean', (
    tester,
  ) async {
    await _open(tester);
    await _native(tester, 'pasting');
    await _native(tester, 'pasted');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(preview, findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('a visitor is asked to sign in', (tester) async {
    await _open(tester, signedIn: false);
    await _native(tester, 'pasting');
    await tester.pump(const Duration(milliseconds: 400));
    expect(preview, findsNothing);
    expect(find.byType(SnackBar), findsOneWidget);
    await _native(tester, 'pasted', _jpeg);
    await tester.pumpAndSettle();
  });

  testWidgets('the phone is told when the message box has the focus', (
    tester,
  ) async {
    final active = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(_channel, (
      call,
    ) async {
      if (call.method == 'setActive') active.add(call.arguments);
      return null;
    });
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        _channel,
        null,
      ),
    );
    await _open(tester);
    await tester.tap(find.byKey(const ValueKey('composer')));
    await tester.pump();
    expect(active.last, true);
    FocusManager.instance.primaryFocus!.unfocus();
    await tester.pump();
    expect(active.last, false);
    await tester.pumpAndSettle();
  });

  testWidgets('the Android keyboard hands its picture to the box', (
    tester,
  ) async {
    await _open(tester);
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('composer')),
    );
    await tester.runAsync(() async {
      field.contentInsertionConfiguration!.onContentInserted(
        KeyboardInsertedContent(
          mimeType: 'image/png',
          uri: 'content://clip/1',
          data: img.encodePng(img.Image(width: 40, height: 20)),
        ),
      );
      await Future<void>.delayed(const Duration(seconds: 2));
    });
    await tester.pumpAndSettle();
    expect(loading, findsNothing);
    expect(preview, findsOneWidget);
  });

  testWidgets('a big screenshot shrinks and see-through parts turn white', (
    tester,
  ) async {
    final picture = img.Image(width: 900, height: 2000, numChannels: 4);
    final small = await tester.runAsync(
      () => shrinkPastedImage(img.encodePng(picture)),
    );
    final result = img.decodeJpg(small!)!;
    expect((result.width, result.height), (720, 1600));
    expect(result.getPixel(300, 300).r, greaterThan(250));
  });
}
