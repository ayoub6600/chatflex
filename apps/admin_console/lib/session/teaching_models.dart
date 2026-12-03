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
