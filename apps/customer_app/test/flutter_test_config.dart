import 'dart:async';

import 'package:design_system/design_system.dart';

/// The living octopus never stops moving, which would keep
/// `pumpAndSettle` waiting forever.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  OctopusCharacter.animate = false;
  await testMain();
}
