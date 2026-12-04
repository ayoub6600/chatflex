import 'package:customer/constant/constant.dart';
import 'package:customer/controllers/wallet_controller.dart';
import 'package:customer/utils/api_utils.dart';
import 'package:customer/utils/dark_theme_provider.dart';
import 'package:customer/utils/preferences.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';
import 'package:provider/provider.dart';

import 'cards/card_vault.dart';
import 'cards/saved_cards_page.dart';
import 'lypay/lypay_api.dart';
import 'lypay/lypay_pages.dart';
import 'moamalat/moamalat_api.dart';
import 'moamalat/moamalat_env.dart';
import 'moamalat/moamalat_topup_page.dart';
import 'moamalat/secure_clipboard.dart';
import 'moamalat/smart_fill_bridge.dart';
import 'moamalat/smart_fill_controller.dart';

/// The only Otlop-specific piece of the cards + Moamalat module: it wires the
/// shared screens to this app's session, API root, language and colours.
class OtlopPayments {
  const OtlopPayments._();

  static bool get _isRtl {
    try {
      return Constant.getLanguage().isRtl ?? true;
    } catch (_) {
      return true;
    }
  }

  static bool _isDark(BuildContext context) {
    try {
      return Provider.of<DarkThemeProvider>(context, listen: false).getThem();
    } catch (_) {
      return false;
    }
  }

  static MoamalatEnv env(BuildContext context) {
    final dark = _isDark(context);
    final ownerId = Constant.getCurrentUserId().isEmpty ? 'guest' : Constant.getCurrentUserId();
    return MoamalatEnv(
      api: HttpMoamalatApi(baseUrl: ApiUtils.baseUrl, token: () => Preferences.getString('laravel_auth_token')),
      vault: CardVault(store: const SecureStorageSecretStore(), ownerId: ownerId),
      clipboard: SecureClipboard(),
      isRtl: _isRtl,
      onWalletChanged: () {
        try {
          final wallet = Get.isRegistered<WalletController>() ? Get.find<WalletController>() : Get.put(WalletController());
          wallet.fetchWallet();
        } catch (_) {}
      },
      // One-tap card fill + terms on the bank's form (iOS; Android keeps the copy helper for now).
      smartFill: SmartFillSupport(bridge: ChannelSmartFillBridge.instance, assistantAsset: 'assets/images/ic_logoapp.png'),
      accent: const Color(0xFFFF6839),
      isDark: dark,
      background: dark ? const Color(0xFF030712) : const Color(0xFFF7F7F9),
      surface: dark ? const Color(0xFF111827) : Colors.white,
      text: dark ? const Color(0xFFF9FAFB) : const Color(0xFF111827),
      muted: dark ? const Color(0xFF9CA3AF) : const Color(0xFF6B7280),
      border: dark ? const Color(0xFF1F2937) : const Color(0xFFE5E7EB),
    );
  }

  /// «بطاقاتي»: the cards kept on this phone.
  static Future<void> openSavedCards(BuildContext context) {
    final e = env(context);
    return Navigator.of(context).push(MaterialPageRoute(builder: (_) => SavedCardsPage(env: e)));
  }

  /// Wallet → bank card top-up: amount, card, then the secure Moamalat page.
  /// The wallet is credited by the server only after the bank confirms.
  static Future<bool> openBankCardTopUp(BuildContext context, {double? amount}) async {
    // Callers often pass the context of a bottom sheet that is closing at the same moment: use the app's
    // own navigator context then, or the page would silently never open.
    if (!context.mounted && Get.context != null) context = Get.context!;
    final e = env(context);
    MoamalatOptions options;
    try {
      options = await e.api.options();
    } catch (_) {
      options = MoamalatOptions.unavailable;
    }
    if (!context.mounted) {
      if (Get.context == null) return false;
      context = Get.context!;
    }
    if (!options.available) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(e.t('الدفع بالبطاقة البنكية غير متاح حالياً. جرّب لاحقاً أو استخدم كرت أطلب.', 'Bank card payment is not available right now. Try later or use an Otlop card.')),
      ));
      return false;
    }
    final paid = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => MoamalatTopUpPage(env: e, options: options, initialAmount: amount)),
    );
    return paid == true;
  }

  /// Wallet → «تحويل LYPay»: the company account, the receipt (read on the phone), then the review status.
  static Future<void> openLypay(BuildContext context) async {
    if (!context.mounted && Get.context != null) context = Get.context!;
    await openLypayFlow(context,
        env: env(context), api: HttpLypayApi(baseUrl: ApiUtils.baseUrl, token: () => Preferences.getString('laravel_auth_token')));
  }
}
