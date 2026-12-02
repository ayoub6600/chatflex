import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  test('parses a model catalog entry from the API contract', () {
    final model = ModelSummary.fromJson({
      'id': 'chatflex-balanced',
      'name': 'ChatFlex Balanced',
      'provider': 'mock',
      'description': 'Local preview',
      'capabilities': ['text', 'vision', 'tools'],
      'relative_cost': 'included',
    });

    expect(model.id, 'chatflex-balanced');
    expect(model.capabilities, contains(AiCapability.vision));
    expect(model.relativeCost, 'included');
  });
}
