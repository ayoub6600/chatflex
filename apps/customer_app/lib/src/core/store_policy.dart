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
}
