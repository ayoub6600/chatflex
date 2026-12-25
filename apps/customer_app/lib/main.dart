import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'src/app.dart';
import 'src/core/crash_reporter.dart';

void main() {
  CrashReporter.install();
  runApp(const ProviderScope(child: ChatFlexApp()));
}
