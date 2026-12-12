import 'dart:async';
import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:chatflex_customer/src/features/share/shared_inbox.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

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

class FakeShareSource implements ShareSource {
  FakeShareSource({this.first = const []});

  final List<SharedMediaFile> first;
  final controller = StreamController<List<SharedMediaFile>>.broadcast();
  int resets = 0;

  @override
  Future<List<SharedMediaFile>> initial() async => first;

  @override
  Stream<List<SharedMediaFile>> changes() => controller.stream;

  @override
  Future<void> reset() async => resets++;

  @override
  Future<Uint8List> read(String path) async => _png;
}

void main() {
  test('text, a link and a photo become one item, then are cleared', () async {
    final source = FakeShareSource(
      first: [
        SharedMediaFile(path: 'شوف هذا', type: SharedMediaType.text),
        SharedMediaFile(path: 'https://example.com', type: SharedMediaType.url),
        SharedMediaFile(path: '/tmp/a.png', type: SharedMediaType.image),
      ],
    );
    final items = <SharedItem>[];
    final inbox = SharedInbox(source: source);
    await inbox.listen(items.add);
    expect(items, hasLength(1));
    expect(items.single.text, 'شوف هذا\nhttps://example.com');
    expect(items.single.photo, _png);
    expect(items.single.photoName, 'shared.png');
    expect(source.resets, 1);

    // A share while the app runs comes through the stream.
    source.controller.add([
      SharedMediaFile(path: 'سؤال ثاني', type: SharedMediaType.text),
    ]);
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(items.last.text, 'سؤال ثاني');
    expect(source.resets, 2);
    await inbox.dispose();
  });

  testWidgets('shared text waits in the box of a new chat, not sent', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = FakeChatApi();
    final source = FakeShareSource();
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          api: api,
          shares: SharedInbox(source: source),
        ),
      ),
    );
    await tester.pumpAndSettle();

    source.controller.add([
      SharedMediaFile(
        path: 'https://example.com/news',
        type: SharedMediaType.url,
      ),
    ]);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const ValueKey('composer')),
    );
    expect(field.controller!.text, 'https://example.com/news');
    expect(api.photos, isEmpty);

    // A shared photo waits as the picture to ask about.
    source.controller.add([
      SharedMediaFile(path: '/tmp/b.jpg', type: SharedMediaType.image),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('photo-preview')), findsOneWidget);
    await tester.tap(find.byTooltip('إرسال'));
    await tester.pumpAndSettle();
    expect(api.photos.single, _png);
  });

  testWidgets('a visitor who shares is offered an account', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final source = FakeShareSource(
      first: [SharedMediaFile(path: 'سلام', type: SharedMediaType.text)],
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ChatScreen(
          api: FakeChatApi(),
          shares: SharedInbox(source: source),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('guest-offer')), findsOneWidget);
  });
}
