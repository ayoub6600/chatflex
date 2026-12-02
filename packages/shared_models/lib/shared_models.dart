library;

enum AccountActionIssue {
  invalidInput,
  unavailable,
  invalidLink,
  rateLimited,
  signedOut,
  network,
}

enum AiCapability { text, vision, imageEdit, realtimeVoice, tools }

class ModelSummary {
  const ModelSummary({
    required this.id,
    required this.name,
    required this.provider,
    required this.description,
    required this.capabilities,
    required this.relativeCost,
  });

  factory ModelSummary.fromJson(Map<String, dynamic> json) => ModelSummary(
    id: json['id'] as String,
    name: json['name'] as String,
    provider: json['provider'] as String,
    description: json['description'] as String,
    capabilities: (json['capabilities'] as List<dynamic>)
        .map((value) => AiCapability.values.byName(value as String))
        .toSet(),
    relativeCost: json['relative_cost'] as String,
  );

  final String id;
  final String name;
  final String provider;
  final String description;
  final Set<AiCapability> capabilities;
  final String relativeCost;
}

class HealthStatus {
  const HealthStatus({required this.status, required this.version});

  factory HealthStatus.fromJson(Map<String, dynamic> json) => HealthStatus(
    status: json['status'] as String,
    version: json['version'] as String,
  );

  final String status;
  final String version;
}
