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

class AiRuntimeSettings {
  const AiRuntimeSettings({
    required this.provider,
    required this.freeModel,
    required this.maxOutputTokens,
    required this.platformDailyLimit,
    required this.accountDailyLimit,
    required this.revision,
    required this.storageReady,
    required this.freeKeyConfigured,
    required this.liveActivationAllowed,
    required this.platformAttemptsToday,
    required this.mailReady,
    this.deepseekKeyConfigured = false,
  });

  factory AiRuntimeSettings.fromJson(Map<String, dynamic> json) =>
      AiRuntimeSettings(
        provider: json['provider'] as String,
        freeModel: json['free_model'] as String,
        maxOutputTokens: json['max_output_tokens'] as int,
        platformDailyLimit: json['platform_daily_limit'] as int,
        accountDailyLimit: json['account_daily_limit'] as int,
        revision: json['revision'] as int,
        storageReady: json['storage_ready'] as bool,
        freeKeyConfigured: json['free_key_configured'] as bool,
        liveActivationAllowed: json['live_activation_allowed'] as bool,
        platformAttemptsToday: json['platform_attempts_today'] as int,
        mailReady: json['mail_ready'] as bool,
        deepseekKeyConfigured:
            json['deepseek_key_configured'] as bool? ?? false,
      );
  final String provider;
  final String freeModel;
  final int maxOutputTokens;
  final int platformDailyLimit;
  final int accountDailyLimit;
  final int revision;
  final bool storageReady;
  final bool freeKeyConfigured;
  final bool liveActivationAllowed;
  final int platformAttemptsToday;
  final bool mailReady;
  final bool deepseekKeyConfigured;
  bool get canActivateLive =>
      storageReady && freeKeyConfigured && liveActivationAllowed;
  bool get canActivateDeepSeek =>
      storageReady && deepseekKeyConfigured && liveActivationAllowed;
}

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
