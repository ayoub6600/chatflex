import 'dart:async';

import 'package:api_client/api_client.dart';
import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

/// Whether this phone can share its location (the page opens over the app).
bool get canLocate =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

/// «استعمل موقعي الحالي»: opens ChatFlex's small location page over the app
/// (the phone asks for permission there, so no new app build is needed),
/// waits for the location and closes the page by itself on iPhone.
/// False when the person gave up or it didn't arrive in time.
Future<bool> shareCurrentLocation(
  ChatFlexApiClient api, {
  required bool Function() active,
  Future<bool> Function(Uri url)? open,
  Future<void> Function()? close,
  Duration every = const Duration(milliseconds: 1200),
  Duration limit = const Duration(minutes: 2),
}) async {
  try {
    final url = Uri.parse(await api.locationLink());
    final opened = open != null
        ? await open(url)
        : await launchUrl(url, mode: LaunchMode.inAppBrowserView);
    if (!opened) return false;
  } catch (_) {
    return false;
  }
  for (var waited = Duration.zero; waited < limit; waited += every) {
    await Future<void>.delayed(every);
    if (!active()) return false;
    try {
      if (await api.locationReady()) {
        await (close ?? _closePage)();
        return true;
      }
    } catch (_) {
      // A blink in the network: the next check asks again.
    }
  }
  return false;
}

Future<void> _closePage() async {
  try {
    if (await supportsCloseForLaunchMode(LaunchMode.inAppBrowserView)) {
      await closeInAppWebView();
    }
  } catch (_) {
    // Android's browser tab stays; the page says to come back.
  }
}
