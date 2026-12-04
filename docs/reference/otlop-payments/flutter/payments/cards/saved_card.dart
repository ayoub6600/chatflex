import 'card_brand.dart';

/// A payment card the customer chose to keep on THIS phone for Moamalat
/// top-ups.
///
/// There is deliberately no CVV anywhere: the security code is never asked
/// for, stored, copied or sent. The number only ever lives in the platform
/// secure store (see `card_vault.dart`) and is never written to the Otlop
/// servers, logs, analytics or Firebase.
class SavedCard {
  const SavedCard({
    required this.id,
    required this.holderName,
    required this.number,
    required this.expMonth,
    required this.expYear,
    this.nickname,
    this.isDefault = false,
    this.addedByScan = false,
  });

  final String id;
  final String holderName;

  /// Digits only. Secret - never log it, never show it in full.
  final String number;
  final int expMonth;

  /// Four digits, e.g. 2028.
  final int expYear;
  final String? nickname;
  final bool isDefault;

  /// The details were read by the camera (and then checked by the customer).
  final bool addedByScan;

  String get last4 => number.length >= 4 ? number.substring(number.length - 4) : number;

  CardBrand get brand => cardBrandOf(number);

  /// `•••• 1234`
  String get masked => '•••• $last4';

  /// `•••• •••• •••• 1234`
  String get maskedLong => '•••• •••• •••• $last4';

  /// `12/28`
  String get expiryText => '${expMonth.toString().padLeft(2, '0')}/${(expYear % 100).toString().padLeft(2, '0')}';

  bool isExpired({DateTime? now}) => CardRules.isExpired(expMonth, expYear, now: now);

  /// The same card with the number blanked out except its last four digits -
  /// safe to keep in screen state. The real number is read from the vault
  /// again only when the customer asks for it (Smart Fill / copy).
  SavedCard redacted() => _RedactedCard(copyWith(number: '${'0' * (number.length > 4 ? number.length - 4 : 0)}$last4'), brand);

  /// Name to show in lists: the nickname if there is one, else the holder.
  String get title => (nickname != null && nickname!.trim().isNotEmpty) ? nickname!.trim() : holderName;

  SavedCard copyWith({
    String? holderName,
    String? number,
    int? expMonth,
    int? expYear,
    String? nickname,
    bool clearNickname = false,
    bool? isDefault,
  }) {
    return SavedCard(
      id: id,
      holderName: holderName ?? this.holderName,
      number: number ?? this.number,
      expMonth: expMonth ?? this.expMonth,
      expYear: expYear ?? this.expYear,
      nickname: clearNickname ? null : (nickname ?? this.nickname),
      isDefault: isDefault ?? this.isDefault,
      addedByScan: addedByScan,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'holder': holderName,
        'number': number,
        'expMonth': expMonth,
        'expYear': expYear,
        if (nickname != null) 'nickname': nickname,
        'isDefault': isDefault,
        if (addedByScan) 'scan': true,
      };

  static SavedCard? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final number = raw['number']?.toString() ?? '';
    final month = int.tryParse(raw['expMonth']?.toString() ?? '');
    final year = int.tryParse(raw['expYear']?.toString() ?? '');
    final id = raw['id']?.toString() ?? '';
    if (id.isEmpty || number.isEmpty || month == null || year == null) return null;
    return SavedCard(
      id: id,
      holderName: raw['holder']?.toString() ?? '',
      number: number,
      expMonth: month,
      expYear: year,
      nickname: raw['nickname']?.toString(),
      isDefault: raw['isDefault'] == true,
      addedByScan: raw['scan'] == true,
    );
  }

  /// Never prints the number, so an accidental `print(card)` stays safe.
  @override
  String toString() => 'SavedCard($masked, $expiryText)';
}

/// A screen-safe copy: the digits are zeros except the last four, but the
/// brand mark stays the real one.
class _RedactedCard extends SavedCard {
  _RedactedCard(SavedCard card, this._brand)
      : super(
          id: card.id,
          holderName: card.holderName,
          number: card.number,
          expMonth: card.expMonth,
          expYear: card.expYear,
          nickname: card.nickname,
          isDefault: card.isDefault,
          addedByScan: card.addedByScan,
        );

  final CardBrand _brand;

  @override
  CardBrand get brand => _brand;
}

/// Input rules for the add / edit card form.
class CardRules {
  const CardRules._();

  static String digitsOnly(String input) => normalizeDigits(input).replaceAll(RegExp(r'\D'), '');

  static bool luhnValid(String digits) {
    if (digits.isEmpty) return false;
    var sum = 0;
    var alternate = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var n = digits.codeUnitAt(i) - 48;
      if (n < 0 || n > 9) return false;
      if (alternate) {
        n *= 2;
        if (n > 9) n -= 9;
      }
      sum += n;
      alternate = !alternate;
    }
    return sum % 10 == 0;
  }

  /// International networks must pass the Luhn check and have one of their
  /// lengths. Local Libyan cards are only length-checked, so a genuine card is
  /// never rejected by a rule that does not apply to it.
  static bool isNumberValid(String input) {
    final digits = digitsOnly(input);
    if (digits.length < 12 || digits.length > 19) return false;
    final brand = cardBrandOf(digits);
    if (!brand.usesLuhn) return true;
    return brand.lengths.contains(digits.length) && luhnValid(digits);
  }

  static bool isHolderValid(String input) => input.trim().length >= 2;

  /// Parses `MM/YY` or `MM/YYYY` (separator optional). Null when malformed.
  static ({int month, int year})? parseExpiry(String input) {
    final digits = digitsOnly(input);
    if (digits.length != 4 && digits.length != 6) return null;
    final month = int.tryParse(digits.substring(0, 2));
    var year = int.tryParse(digits.substring(2));
    if (month == null || year == null || month < 1 || month > 12) return null;
    if (digits.length == 4) year += 2000;
    return (month: month, year: year);
  }

  /// A card is usable until the END of its expiry month.
  static bool isExpired(int month, int year, {DateTime? now}) {
    final today = now ?? DateTime.now();
    return year < today.year || (year == today.year && month < today.month);
  }

  static bool isExpiryValid(String input, {DateTime? now}) {
    final parsed = parseExpiry(input);
    return parsed != null && parsed.year <= (now ?? DateTime.now()).year + 20 && !isExpired(parsed.month, parsed.year, now: now);
  }
}

/// Arabic-Indic and Persian digits -> Latin, so an Arabic keyboard works.
String normalizeDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  final out = StringBuffer();
  for (final rune in input.runes) {
    final ch = String.fromCharCode(rune);
    final a = arabic.indexOf(ch);
    final p = persian.indexOf(ch);
    out.write(a >= 0 ? '$a' : (p >= 0 ? '$p' : ch));
  }
  return out.toString();
}
