import 'package:flutter/foundation.dart';

/// What the store the app was installed from lets it show.
///
/// The App Store only allows digital plans to be sold through Apple's own
/// in-app purchase (guideline 3.1.1), and does not allow pointing people to
/// other ways to pay (3.1.3). Until plans are sold through Apple, the iPhone
/// app shows no prices, payment methods or recharge codes. Customers keep the
/// free messages, and a plan bought on Android or the web still works there.
abstract final class StorePolicy {
  static bool? debugPurchases;

  static bool get purchases =>
      debugPurchases ?? (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS);

  static bool? debugChatSharing;

  /// Sharing a whole chat by public link (App Store guideline 1.2): other
  /// people would see it with no way to report or block from inside the app,
  /// so the iPhone app does not offer it. A shared reply still goes through
  /// the phone's own share sheet as text.
  static bool get chatSharing =>
      debugChatSharing ??
      (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS);
}
