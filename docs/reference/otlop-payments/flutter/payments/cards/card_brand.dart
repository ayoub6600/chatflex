/// The card network, read from the first digits (the BIN/IIN). Used only to
/// draw the right mark on the card and to choose how strictly the number is
/// checked - never sent anywhere.
enum CardBrand { visa, mastercard, amex, unionpay, maestro, local }

extension CardBrandInfo on CardBrand {
  String get label {
    switch (this) {
      case CardBrand.visa:
        return 'VISA';
      case CardBrand.mastercard:
        return 'Mastercard';
      case CardBrand.amex:
        return 'AMEX';
      case CardBrand.unionpay:
        return 'UnionPay';
      case CardBrand.maestro:
        return 'Maestro';
      case CardBrand.local:
        return '';
    }
  }

  /// International networks always carry a Luhn check digit. Local Libyan
  /// switch cards may not, so they are only length-checked.
  bool get usesLuhn => this != CardBrand.local;

  /// The length the number is grouped and validated against.
  List<int> get lengths {
    switch (this) {
      case CardBrand.amex:
        return const [15];
      case CardBrand.visa:
        return const [13, 16, 19];
      case CardBrand.mastercard:
        return const [16];
      case CardBrand.unionpay:
        return const [16, 17, 18, 19];
      case CardBrand.maestro:
        return const [12, 13, 14, 15, 16, 17, 18, 19];
      case CardBrand.local:
        return const [12, 13, 14, 15, 16, 17, 18, 19];
    }
  }
}

CardBrand cardBrandOf(String digits) {
  final d = digits.replaceAll(RegExp(r'\D'), '');
  if (d.isEmpty) return CardBrand.local;
  if (d.startsWith('4')) return CardBrand.visa;
  if (d.length >= 2) {
    final two = int.parse(d.substring(0, 2));
    if (two >= 51 && two <= 55) return CardBrand.mastercard;
    if (two == 34 || two == 37) return CardBrand.amex;
    if (two == 62) return CardBrand.unionpay;
    if (two == 50 || (two >= 56 && two <= 58) || two == 67 || two == 63) return CardBrand.maestro;
  }
  if (d.length >= 4) {
    final four = int.parse(d.substring(0, 4));
    if (four >= 2221 && four <= 2720) return CardBrand.mastercard;
  }
  return CardBrand.local;
}

/// `4111111111111111` -> `4111 1111 1111 1111`; Amex is grouped 4-6-5.
String groupCardNumber(String digits) {
  final d = digits.replaceAll(RegExp(r'\D'), '');
  final groups = cardBrandOf(d) == CardBrand.amex ? const [4, 6, 5] : const [4, 4, 4, 4, 4];
  final out = <String>[];
  var i = 0;
  for (final g in groups) {
    if (i >= d.length) break;
    final end = (i + g) > d.length ? d.length : i + g;
    out.add(d.substring(i, end));
    i = end;
  }
  if (i < d.length) out.add(d.substring(i));
  return out.join(' ');
}
