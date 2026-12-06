import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// «شارك الشاشة» (iPhone): Apple's broadcast sheet starts our extension,
/// which hands about one small picture of the screen a second to the app,
/// also while the person is in another app.
class ScreenShare {
  ScreenShare({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('chatflex/screen_share'),
      _events = events ?? const EventChannel('chatflex/screen_share/events');

  final MethodChannel _methods;
  final EventChannel _events;

  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// Shows Apple's "Start Broadcast" sheet for ChatFlex.
  Future<void> pick() => _methods.invokeMethod<void>('pick');

  Future<bool> sharing() async =>
      await _methods.invokeMethod<bool>('sharing') ?? false;

  /// Frames ({type: frame, jpeg, changed}) and state ({type: state, sharing}).
  Stream<Map<Object?, Object?>> get events =>
      _events.receiveBroadcastStream().where((e) => e is Map).cast();
}
