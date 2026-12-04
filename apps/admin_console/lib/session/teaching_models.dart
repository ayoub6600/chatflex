class Escalation {
  const Escalation({required this.id, required this.question, this.reason});

  factory Escalation.fromJson(Map<String, dynamic> json) => Escalation(
    id: json['id'] as int,
    question: json['question'] as String,
    reason: json['reason'] as String?,
  );

  final int id;
  final String question;
  final String? reason;
}

class EscalationPage {
  const EscalationPage({required this.items, required this.pending});

  factory EscalationPage.fromJson(Map<String, dynamic> json) => EscalationPage(
    items: (json['data'] as List)
        .map((row) => Escalation.fromJson(row as Map<String, dynamic>))
        .toList(),
    pending: (json['meta'] as Map<String, dynamic>)['pending'] as int,
  );

  final List<Escalation> items;
  final int pending;
}

class DialectLesson {
  const DialectLesson({
    required this.id,
    required this.phrase,
    required this.guidance,
    required this.active,
    required this.source,
  });

  factory DialectLesson.fromJson(Map<String, dynamic> json) => DialectLesson(
    id: json['id'] as int,
    phrase: json['phrase'] as String,
    guidance: json['guidance'] as String,
    active: json['active'] as bool,
    source: json['source'] as String,
  );

  final int id;
  final String phrase;
  final String guidance;
  final bool active;
  final String source;
}

class StyleSample {
  const StyleSample({
    required this.id,
    required this.text,
    required this.mood,
    required this.active,
  });

  factory StyleSample.fromJson(Map<String, dynamic> json) => StyleSample(
    id: json['id'] as int,
    text: json['text'] as String,
    mood: json['mood'] as String,
    active: json['active'] as bool,
  );

  final int id;
  final String text;
  final String mood;
  final bool active;
}

class BillingPlan {
  const BillingPlan({
    required this.id,
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.priceMinor,
    required this.minorUnit,
    required this.periodDays,
    required this.messageUnits,
    required this.active,
    this.priceUsdCents,
  });

  factory BillingPlan.fromJson(Map<String, dynamic> json) => BillingPlan(
    id: json['id'] as int,
    code: json['code'] as String,
    nameAr: json['name_ar'] as String,
    nameEn: json['name_en'] as String,
    priceMinor: json['price_minor'] as int,
    minorUnit: json['minor_unit'] as int,
    periodDays: json['period_days'] as int,
    messageUnits: json['message_units'] as int,
    active: json['active'] as bool,
    priceUsdCents: json['price_usd_cents'] as int?,
  );

  final int id;
  final String code;
  final String nameAr;
  final String nameEn;
  final int priceMinor;
  final int minorUnit;
  final int periodDays;
  final int messageUnits;
  final bool active;

  /// Price in US cents when the dinar price follows the exchange rate.
  final int? priceUsdCents;

  /// Dollar price such as "1.50", or null when the plan is priced in dinars only.
  String? get usd => priceUsdCents == null
      ? null
      : '${priceUsdCents! ~/ 100}.${'${priceUsdCents! % 100}'.padLeft(2, '0')}';

  /// Price in dinars without trailing zeros, for example "15" or "7.5".
  String get price {
    final whole = priceMinor ~/ minorUnit;
    final fraction = priceMinor % minorUnit;
    if (fraction == 0) return '$whole';
    final digits = '$minorUnit'.length - 1;
    return '$whole.${'$fraction'.padLeft(digits, '0').replaceFirst(RegExp(r'0+$'), '')}';
  }
}

/// How the voice should say a written word in Libyan Arabic.
class Pronunciation {
  const Pronunciation({
    required this.id,
    required this.phrase,
    required this.spoken,
    required this.active,
  });

  factory Pronunciation.fromJson(Map<String, dynamic> json) => Pronunciation(
    id: json['id'] as int,
    phrase: json['phrase'] as String,
    spoken: json['spoken'] as String,
    active: json['active'] as bool,
  );

  final int id;
  final String phrase;
  final String spoken;
  final bool active;
}
