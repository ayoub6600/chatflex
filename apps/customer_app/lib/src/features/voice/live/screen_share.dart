import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// «شارك الشاشة»: about one small picture of the screen a second goes to the
/// app, also while the person is in another app. iPhone: Apple's broadcast
/// sheet starts our extension. Android: the system's "start casting" dialog
/// starts a screen capture service (ScreenShare.kt).
class ScreenShare {
  ScreenShare({MethodChannel? methods, EventChannel? events})
    : _methods = methods ?? const MethodChannel('chatflex/screen_share'),
      _events = events ?? const EventChannel('chatflex/screen_share/events');

  final MethodChannel _methods;
  final EventChannel _events;

  static bool get available =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  static bool get android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Starts or stops sharing: Apple's "Start Broadcast" sheet on iPhone,
  /// Android's own screen-capture dialog (or stop, when already sharing).
  Future<void> pick() => _methods.invokeMethod<void>('pick');

  /// Ends sharing with the call. Only Apple's own sheet can stop an iPhone
  /// broadcast, so there it is shown with «Stop Broadcast».
  Future<void> stop() => android
      ? _methods.invokeMethod<void>('stop')
      : _methods.invokeMethod<void>('pick');

  Future<bool> sharing() async =>
      await _methods.invokeMethod<bool>('sharing') ?? false;

  /// Frames ({type: frame, jpeg, changed}) and state ({type: state, sharing}).
  Stream<Map<Object?, Object?>> get events =>
      _events.receiveBroadcastStream().where((e) => e is Map).cast();
}
