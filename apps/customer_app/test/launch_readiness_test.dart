import 'dart:async';
import 'dart:convert';

import 'package:chatflex_customer/src/core/crash_reporter.dart';
import 'package:chatflex_customer/src/features/chat/chat_screen.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'chat_history_test.dart' show HistoryApi;

/// Holds the first answers until the test lets them through, like a slow network.
class SlowApi extends HistoryApi {
  final gate = Completer<void>();
  int? fails;

  Future<void> _wait() async {
    await gate.future;
    if (fails case final int status) {
      final options = RequestOptions(path: '/');
      throw DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: status),
      );
    }
  }

  @override
  Future<Map<String, dynamic>> currentUser() async {
    await _wait();
    return super.currentUser();
  }
}

void main() {
  Future<SlowApi> open(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'chat_cache_user': jsonEncode({'name': 'سالم', 'email': 's@t.ly'}),
      'chat_cache_history': jsonEncode([
        {'id': 9, 'title': 'دردشة محفوظة'},
      ]),
    });
    FlutterSecureStorage.setMockInitialValues({'chatflex_session': 'test'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(1200, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = SlowApi();
    await tester.pumpWidget(MaterialApp(home: ChatScreen(api: api)));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    return api;
  }

  testWidgets('the account and chats show before a slow server answers', (
    tester,
  ) async {
    final api = await open(tester);
    expect(find.text('سالم'), findsOneWidget);
    expect(find.text('دردشة محفوظة'), findsOneWidget);

    api.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('دردشة محفوظة'), findsNothing);
  });

  testWidgets('a restarting server does not sign the customer out', (
    tester,
  ) async {
    final api = await open(tester);
    api.fails = 503;
    api.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('سالم'), findsOneWidget);
  });

  testWidgets('a session the server ended signs out', (tester) async {
    final api = await open(tester);
    api.fails = 401;
    api.gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('سالم'), findsNothing);
    expect(find.text('دردشة محفوظة'), findsNothing);
  });

  testWidgets('the first screen shows the four main things', (tester) async {
    final api = await open(tester);
    api.gate.complete();
    await tester.pumpAndSettle();
    for (final key in ['home-voice', 'home-draw', 'home-study']) {
      expect(find.byKey(ValueKey(key)), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('starter-snap')), findsOneWidget);

    expect(find.byKey(const ValueKey('sidebar-expenses')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('sidebar-more')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('sidebar-expenses')), findsOneWidget);
  });

  group('crash reports', () {
    late List<Map<String, Object?>> sent;
    late CrashReporter reporter;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      sent = [];
      reporter = CrashReporter(
        version: '1.0.0+15',
        send:
            ({
              required kind,
              code,
              message,
              platform,
              appVersion,
              context = const {},
            }) async => sent.add({
              'kind': kind,
              'message': message,
              'version': appVersion,
              ...context,
            }),
      );
    });

    test('sends an uncaught error once, with where it happened', () {
      for (var i = 0; i < 3; i++) {
        reporter.uncaught(StateError('طاح'), StackTrace.current);
      }
      expect(sent.single['kind'], 'uncaught');
      expect(sent.single['version'], '1.0.0+15');
      expect('${sent.single['stack']}', isNotEmpty);
    });

    test('ignores dropped connections and pictures that did not load', () {
      reporter.uncaught(
        DioException(requestOptions: RequestOptions(path: '/')),
        StackTrace.empty,
      );
      reporter.flutterError(
        FlutterErrorDetails(
          exception: Exception('404'),
          library: 'image resource service',
        ),
      );
      expect(sent, isEmpty);
    });

    test('a loop of different errors stops at ten', () {
      for (var i = 0; i < 30; i++) {
        reporter.uncaught(StateError('$i'), StackTrace.empty);
      }
      expect(sent, hasLength(10));
    });

    test('knows the last run died on screen, not after leaving it', () async {
      await reporter.checkLastRun();
      expect(sent, isEmpty);
      await reporter.markOpen(false);
      await reporter.checkLastRun();
      expect(sent, isEmpty);
      await reporter.checkLastRun();
      expect(sent.single['kind'], 'app_died');
    });
  });
}
