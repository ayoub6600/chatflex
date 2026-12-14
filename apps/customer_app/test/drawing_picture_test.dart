import 'dart:convert';
import 'dart:typed_data';

import 'package:chatflex_customer/src/features/chat/drawing_picture.dart';
import 'package:chatflex_customer/src/features/chat/message_bubble.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _Status implements HttpClientAdapter {
  _Status(this.status);
  String status;
  final asked = <Uri>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    asked.add(options.uri);
    return ResponseBody.fromString(
      jsonEncode({
        'data': {'status': status, 'elapsed_ms': 0},
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  final url = Uri.parse('https://chatflex.test/api/v1/drawings/${'a' * 40}');

  test('progress rises quickly, slows down and stops at 95 % until ready', () {
    expect(DrawingPicture.estimate(Duration.zero), 0);
    expect(
      DrawingPicture.estimate(const Duration(seconds: 5)),
      greaterThan(.4),
    );
    expect(DrawingPicture.estimate(const Duration(minutes: 5)), .95);
    expect(DrawingPicture.isDrawing(url), isTrue);
    expect(
      DrawingPicture.isDrawing(Uri.parse('https://upload.wikimedia.org/x.jpg')),
      isFalse,
    );
  });

  testWidgets(
    'a drawing plays the snake game with a percent, then shows the picture',
    (tester) async {
      final adapter = _Status('pending');
      final dio = Dio()..httpClientAdapter = adapter;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DrawingPicture(url: url, client: dio),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 3));

      expect(find.byType(SnakeGame), findsOneWidget);
      expect(find.byKey(const ValueKey('drawing-percent')), findsOneWidget);
      expect(adapter.asked.first.path, endsWith('/status'));

      adapter.status = 'ready';
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(SnakeGame), findsNothing);
      expect(find.byType(ShownPicture), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a failed drawing says so instead of spinning forever', (
    tester,
  ) async {
    final dio = Dio()..httpClientAdapter = _Status('failed');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DrawingPicture(url: url, client: dio),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.byType(SnakeGame), findsNothing);
    expect(find.textContaining('😔'), findsOneWidget);
  });
}
