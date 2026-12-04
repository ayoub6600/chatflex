import 'package:flutter/material.dart';

import '../cards/card_vault.dart';
import 'moamalat_api.dart';
import 'secure_clipboard.dart';

export '../cards/saved_card.dart' show normalizeDigits;
import 'smart_fill_controller.dart';

/// Everything the Moamalat screens need from the host app, so the screens
/// themselves stay free of app globals (and testable).
class MoamalatEnv {
  MoamalatEnv({
    required this.api,
    required this.vault,
    required this.clipboard,
    required this.isRtl,
    this.onWalletChanged,
    this.smartFill,
    this.accent = const Color(0xFFFF6839),
    this.isDark = false,
    this.background = const Color(0xffF6F8FC),
    this.surface = Colors.white,
    this.text = const Color(0xff102A56),
    this.muted = const Color(0xff6B7A90),
    this.border = const Color(0xffE1E7F0),
  });

  final MoamalatApi api;
  final CardVault vault;
  final SecureClipboard clipboard;
  final bool isRtl;

  /// Called after a top-up is confirmed, so the wallet balance and history
  /// reload from the server.
  final VoidCallback? onWalletChanged;

  /// Smart Fill (card fill + terms in one tap) when this platform supports it; null keeps the classic helper.
  final SmartFillSupport? smartFill;

  final bool isDark;
  final Color accent;
  final Color background;
  final Color surface;
  final Color text;
  final Color muted;
  final Color border;

  String t(String ar, String en) => isRtl ? ar : en;

  TextDirection get direction => isRtl ? TextDirection.rtl : TextDirection.ltr;

  /// Otlop's Urbanist faces (one family per weight); Arabic falls back to the system font.
  TextStyle style({double size = 14, FontWeight weight = FontWeight.w600, Color? color}) =>
      TextStyle(fontFamily: _family(weight), fontSize: size, fontWeight: weight, color: color ?? text, height: 1.35);

  static String _family(FontWeight w) {
    if (w.index >= FontWeight.w800.index) return 'Urbanist-ExtraBold';
    if (w.index >= FontWeight.w700.index) return 'Urbanist-Bold';
    if (w.index >= FontWeight.w600.index) return 'Urbanist-SemiBold';
    if (w.index >= FontWeight.w500.index) return 'Urbanist-Medium';
    return 'Urbanist-Regular';
  }
}
