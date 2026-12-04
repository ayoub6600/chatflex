/// Reads a bank app's transfer screenshot (LYPay / instant transfer) on the phone and pulls out the amount and the
/// operation reference, so the customer does not have to type them and the admin sees what the picture says.
///
/// It only suggests: the customer confirms the amount, and the admin always checks the picture itself. Pure Dart: the
/// text comes from the on-device recogniser (Apple Vision / ML Kit) and nothing leaves the phone here.
library;

import '../cards/saved_card.dart' show normalizeDigits;

class ReceiptReading {
  const ReceiptReading({this.amount, this.reference});

  final double? amount;
  final String? reference;

  bool get isEmpty => amount == null && reference == null;
}

final RegExp _currency = RegExp(r'(د\.?\s?ل|دينار|LYD|L\.?Y\.?D|LD\b)', caseSensitive: false);
final RegExp _amountWord = RegExp(r'(المبلغ|القيمة|قيمة\s*التحويل|مبلغ\s*التحويل|amount|total|الإجمالي|الاجمالي)', caseSensitive: false);
final RegExp _referenceWord = RegExp(
    r'(رقم\s*(?:العملية|المرجع|الحوالة|التحويل|المعاملة)|المرجع|مرجع|reference|ref\.?|transaction\s*(?:id|no\.?|number)?|trx|rrn)',
    caseSensitive: false);
final RegExp _feeWord = RegExp(r'(رسوم|عمولة|fee|commission|الرصيد|balance)', caseSensitive: false);
final RegExp _number = RegExp(r'(?<![\d.,])(\d{1,3}(?:[,\s]\d{3})+|\d+)(?:[.,](\d{1,3}))?(?![\d])');

/// [lines] in reading order, as the recogniser returned them.
ReceiptReading readReceipt(List<String> lines) {
  final rows = lines.map((l) => normalizeDigits(l).replaceAll('٫', '.').replaceAll('،', ',').trim()).where((l) => l.isNotEmpty).toList();
  return ReceiptReading(amount: _amount(rows), reference: _reference(rows));
}

double? _parse(RegExpMatch m) {
  final whole = m.group(1)!.replaceAll(RegExp(r'[,\s]'), '');
  final frac = m.group(2);
  return double.tryParse(frac == null ? whole : '$whole.$frac');
}

double? _amount(List<String> rows) {
  final scored = <({double value, int score})>[];
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    if (_feeWord.hasMatch(row)) continue; // a fee or the remaining balance is not the transfer
    final hasCurrency = _currency.hasMatch(row);
    final labelled = _amountWord.hasMatch(row) || (i > 0 && _amountWord.hasMatch(rows[i - 1]) && !_feeWord.hasMatch(rows[i - 1]));
    if (!hasCurrency && !labelled) continue;
    for (final m in _number.allMatches(row)) {
      final v = _parse(m);
      if (v == null || v <= 0 || v > 100000) continue;
      // Long digit runs are account numbers, IBAN parts or references, not amounts.
      if (m.group(1)!.replaceAll(RegExp(r'[,\s]'), '').length > 6) continue;
      scored.add((value: v, score: (labelled ? 2 : 0) + (hasCurrency ? 2 : 0)));
    }
  }
  if (scored.isEmpty) return null;
  scored.sort((a, b) => b.score.compareTo(a.score));
  final best = scored.first;
  // Two different amounts with the same confidence: do not guess.
  final rivals = scored.where((s) => s.score == best.score && s.value != best.value);
  return rivals.isEmpty ? best.value : null;
}

String? _reference(List<String> rows) {
  for (var i = 0; i < rows.length; i++) {
    final row = rows[i];
    final label = _referenceWord.firstMatch(row);
    if (label == null) continue;
    final after = row.substring(label.end);
    final candidates = [after, if (i + 1 < rows.length) rows[i + 1]];
    for (final c in candidates) {
      final m = RegExp(r'([A-Za-z0-9][A-Za-z0-9\-]{5,39})').allMatches(c).where((m) => RegExp(r'\d').hasMatch(m.group(1)!));
      if (m.isNotEmpty) return m.first.group(1);
    }
  }
  return null;
}
