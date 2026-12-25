import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_configuration.dart';

typedef CrashSend = Future<void> Function({
  required String kind,
  String? code,
  String? message,
  String? platform,
  String? appVersion,
  Map<String, Object?> context,
});

/// Tells the owner's «الأخطاء» page about crashes on customers' phones:
/// errors nothing caught, screens that failed to draw, and the app dying
/// while it was open. Never what the customer wrote.
class CrashReporter {
  CrashReporter({CrashSend? send, this.version})
    : _send =
          send ??
          ChatFlexApiClient(baseUrl: ApiConfiguration.baseUrl).reportError;

  final CrashSend _send;

  /// The app's version, read once at start.
  String? version;

  static const _openKey = 'chatflex_app_open';

  /// A loop of the same crash must not flood the server.
  static const _maxPerRun = 10;

  final _seen = <String>{};

  static CrashReporter? _instance;
  static AppLifecycleListener? _lifecycle;

  /// Release builds only; the developer sees errors in the console anyway.
  static void install() {
    if (!kReleaseMode || _instance != null || ApiConfiguration.baseUrl == '') {
      return;
    }
    WidgetsFlutterBinding.ensureInitialized();
    final reporter = _instance = CrashReporter();
    final before = FlutterError.onError;
    FlutterError.onError = (details) {
      before?.call(details);
      reporter.flutterError(details);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      reporter.uncaught(error, stack);
      return true;
    };
    unawaited(reporter._start());
    if (!kIsWeb) {
      _lifecycle = AppLifecycleListener(
        onResume: () => unawaited(reporter.markOpen(true)),
        onInactive: () => unawaited(reporter.markOpen(false)),
      );
    }
  }

  /// Keeps the listener alive for the whole run.
  static AppLifecycleListener? get lifecycle => _lifecycle;

  Future<void> _start() async {
    try {
      final info = await PackageInfo.fromPlatform();
      version = '${info.version}+${info.buildNumber}';
    } catch (_) {}
    if (!kIsWeb) await checkLastRun();
  }

  /// The mark left by the last run says it was open when it ended: the phone
  /// or a crash killed it, as leaving the app removes the mark first.
  Future<void> checkLastRun() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_openKey) == true) {
        _report(
          'app_died',
          'foreground',
          'The app closed while it was open',
          null,
        );
      }
      await prefs.setBool(_openKey, true);
    } catch (_) {}
  }

  Future<void> markOpen(bool open) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_openKey, open);
    } catch (_) {}
  }

  void flutterError(FlutterErrorDetails details) {
    // A picture that did not load is shown as such, it is not a crash.
    if (details.silent || details.library == 'image resource service') return;
    _report(
      details.library == 'widgets library' ? 'crash' : 'ui_error',
      details.exception.runtimeType.toString(),
      details.exceptionAsString(),
      details.stack,
    );
  }

  void uncaught(Object error, StackTrace stack) {
    // A dropped connection is the network's, not a bug.
    if (error is DioException && error.response == null) return;
    _report('uncaught', error.runtimeType.toString(), '$error', stack);
  }

  void _report(String kind, String code, String message, StackTrace? stack) {
    final short = message.length > 400 ? message.substring(0, 400) : message;
    if (_seen.length >= _maxPerRun || !_seen.add('$kind|$code|$short')) return;
    final frames = stack?.toString().split('\n').take(12).join('\n');
    unawaited(
      _send(
        kind: kind,
        code: code.length > 80 ? code.substring(0, 80) : code,
        message: short,
        platform: kIsWeb ? 'web' : defaultTargetPlatform.name,
        appVersion: version,
        context: {
          if (frames != null && frames.trim().isNotEmpty)
            'stack': frames.length > 1500 ? frames.substring(0, 1500) : frames,
        },
      ).catchError((_) {}),
    );
  }
}
