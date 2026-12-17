import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_models/shared_models.dart';

import 'credentials_stub.dart'
    if (dart.library.js_interop) 'credentials_web.dart';
import 'teaching_models.dart';

export 'teaching_models.dart';

class AdminApi extends ChatFlexApiClient {
  AdminApi({Dio? client})
    : http =
          client ??
          Dio(
            BaseOptions(
              baseUrl: const String.fromEnvironment(
                'CHATFLEX_API_URL',
                defaultValue: kReleaseMode ? '' : 'http://127.0.0.1:8000',
              ),
              headers: {'Accept': 'application/json'},
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 20),
            ),
          ),
      super(baseUrl: '') {
    enableCookies(http);
    http.interceptors.add(
      InterceptorsWrapper(
        onError: (error, handler) {
          if (error.response?.statusCode == 401 ||
              error.response?.statusCode == 403) {
            onSessionLost?.call();
          }
          handler.next(error);
        },
      ),
    );
  }
  final Dio http;
  VoidCallback? onSessionLost;

  Future<AiRuntimeSettings> aiSettings() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/ai-settings',
    );
    return AiRuntimeSettings.fromJson(
      result.data!['data'] as Map<String, dynamic>,
    );
  }

  Future<AiRuntimeSettings> updateAiSettings(
    Map<String, dynamic> settings,
  ) async {
    final csrf = await http.get<Map<String, dynamic>>('/admin/auth/csrf');
    final result = await http.put<Map<String, dynamic>>(
      '/admin/api/ai-settings',
      data: {...settings, '_token': csrf.data!['csrf_token']},
    );
    return AiRuntimeSettings.fromJson(
      result.data!['data'] as Map<String, dynamic>,
    );
  }

  Future<String> _csrf() async {
    final csrf = await http.get<Map<String, dynamic>>('/admin/auth/csrf');
    return csrf.data!['csrf_token'] as String;
  }

  Future<EscalationPage> escalations() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/teaching/escalations',
    );
    return EscalationPage.fromJson(result.data!);
  }

  Future<DialectLesson> answerEscalation(
    int id, {
    required String answer,
    String? phrase,
    String? customerReply,
  }) async {
    final token = await _csrf();
    final result = await http.post<Map<String, dynamic>>(
      '/admin/api/teaching/escalations/$id/answer',
      data: {
        'answer': answer,
        'phrase': ?phrase,
        'reply_to_customer': customerReply != null,
        'customer_reply': ?customerReply,
        '_token': token,
      },
    );
    return DialectLesson.fromJson(result.data!['data'] as Map<String, dynamic>);
  }

  Future<RatedReplyPage> ratedReplies({String status = 'pending'}) async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/teaching/feedback',
      queryParameters: {'status': status},
    );
    return RatedReplyPage.fromJson(result.data!);
  }

  /// [decision] is approve, reject or pending (back to review).
  Future<void> reviewRatedReply(
    int id, {
    required String decision,
    String? idealReply,
  }) async {
    final token = await _csrf();
    await http.post<void>(
      '/admin/api/teaching/feedback/$id/review',
      data: {'decision': decision, 'ideal_reply': ?idealReply, '_token': token},
    );
  }

  /// Approved examples as JSON Lines ([kind] is sft or preference).
  Future<String> exportRatedReplies(String kind) async {
    final result = await http.get<String>(
      '/admin/api/teaching/feedback/export',
      queryParameters: {'kind': kind},
      options: Options(responseType: ResponseType.plain),
    );
    return result.data ?? '';
  }

  Future<void> dismissEscalation(int id) async {
    final token = await _csrf();
    await http.post<void>(
      '/admin/api/teaching/escalations/$id/dismiss',
      data: {'_token': token},
    );
  }

  Future<List<DialectLesson>> lessons() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/teaching/lessons',
    );
    return (result.data!['data'] as List)
        .map((row) => DialectLesson.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<DialectLesson> saveLesson({
    int? id,
    required String phrase,
    required String guidance,
    required bool active,
  }) async {
    final token = await _csrf();
    final data = {
      'phrase': phrase,
      'guidance': guidance,
      'active': active,
      '_token': token,
    };
    final result = id == null
        ? await http.post<Map<String, dynamic>>(
            '/admin/api/teaching/lessons',
            data: data,
          )
        : await http.put<Map<String, dynamic>>(
            '/admin/api/teaching/lessons/$id',
            data: data,
          );
    return DialectLesson.fromJson(result.data!['data'] as Map<String, dynamic>);
  }

  Future<List<StyleSample>> styleSamples() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/teaching/samples',
    );
    return (result.data!['data'] as List)
        .map((row) => StyleSample.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<void> setSampleActive(int id, {required bool active}) async {
    final token = await _csrf();
    await http.put<void>(
      '/admin/api/teaching/samples/$id',
      data: {'active': active, '_token': token},
    );
  }

  Future<List<Pronunciation>> pronunciations() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/speech/pronunciations',
    );
    return (result.data!['data'] as List)
        .map((row) => Pronunciation.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<Pronunciation> savePronunciation({
    int? id,
    required String phrase,
    required String spoken,
    required bool active,
  }) async {
    final token = await _csrf();
    final data = {
      'phrase': phrase,
      'spoken': spoken,
      'active': active,
      '_token': token,
    };
    final result = id == null
        ? await http.post<Map<String, dynamic>>(
            '/admin/api/speech/pronunciations',
            data: data,
          )
        : await http.put<Map<String, dynamic>>(
            '/admin/api/speech/pronunciations/$id',
            data: data,
          );
    return Pronunciation.fromJson(result.data!['data'] as Map<String, dynamic>);
  }

  Future<void> deletePronunciation(int id) async {
    final token = await _csrf();
    await http.delete<void>(
      '/admin/api/speech/pronunciations/$id',
      data: {'_token': token},
    );
  }

  Future<List<DictationWord>> dictationWords() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/dictation/words',
    );
    return (result.data!['data'] as List)
        .map((row) => DictationWord.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<DictationWord> saveDictationWord({
    int? id,
    required String? heard,
    required String written,
    required bool active,
  }) async {
    final token = await _csrf();
    final data = {
      'heard': heard ?? '',
      'written': written,
      'active': active,
      '_token': token,
    };
    final result = id == null
        ? await http.post<Map<String, dynamic>>(
            '/admin/api/dictation/words',
            data: data,
          )
        : await http.put<Map<String, dynamic>>(
            '/admin/api/dictation/words/$id',
            data: data,
          );
    return DictationWord.fromJson(result.data!['data'] as Map<String, dynamic>);
  }

  Future<void> deleteDictationWord(int id) async {
    final token = await _csrf();
    await http.delete<void>(
      '/admin/api/dictation/words/$id',
      data: {'_token': token},
    );
  }

  /// How the voice will read [text] with the current dictionary.
  Future<String> previewPronunciation(String text) async {
    final token = await _csrf();
    final result = await http.post<Map<String, dynamic>>(
      '/admin/api/speech/preview',
      data: {'text': text, '_token': token},
    );
    return (result.data!['data'] as Map<String, dynamic>)['spoken'] as String;
  }

  Future<List<BillingPlan>> billingPlans() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/billing/plans',
    );
    return (result.data!['data'] as List)
        .map((row) => BillingPlan.fromJson(row as Map<String, dynamic>))
        .toList();
  }

  Future<BillingPlan> savePlan(Map<String, dynamic> plan, {int? id}) async {
    final data = {...plan, '_token': await _csrf()};
    final result = id == null
        ? await http.post<Map<String, dynamic>>(
            '/admin/api/billing/plans',
            data: data,
          )
        : await http.put<Map<String, dynamic>>(
            '/admin/api/billing/plans/$id',
            data: data,
          );
    return BillingPlan.fromJson(result.data!['data'] as Map<String, dynamic>);
  }

  /// The current dinar-per-dollar rate, or null when none was set yet.
  Future<Map<String, dynamic>?> exchangeRate() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/billing/exchange-rate',
    );
    return (result.data!['data'] as Map<String, dynamic>)['current']
        as Map<String, dynamic>?;
  }

  /// Reads the Telegram channels now and returns the current rate.
  Future<Map<String, dynamic>?> refreshExchangeRate() async {
    final result = await http.post<Map<String, dynamic>>(
      '/admin/api/billing/exchange-rate/refresh',
      data: {'_token': await _csrf()},
    );
    return (result.data!['data'] as Map<String, dynamic>)['current']
        as Map<String, dynamic>?;
  }

  /// Saves the margin added on top of the market rate; returns how many
  /// plans were repriced, or -1 when the server rejected the margin.
  Future<int> setRateMargin(String margin) async {
    try {
      final result = await http.put<Map<String, dynamic>>(
        '/admin/api/billing/exchange-rate/settings',
        data: {'margin': margin, '_token': await _csrf()},
      );
      return (result.data!['data'] as Map<String, dynamic>)['plans_repriced']
          as int;
    } on DioException catch (error) {
      if (error.response?.statusCode == 422) return -1;
      rethrow;
    }
  }

  /// Saves a new rate and returns how many dollar-priced plans were repriced,
  /// or -1 when the server rejected the rate.
  Future<int> setExchangeRate(String rate) async {
    try {
      final result = await http.put<Map<String, dynamic>>(
        '/admin/api/billing/exchange-rate',
        data: {'rate': rate, '_token': await _csrf()},
      );
      return (result.data!['data'] as Map<String, dynamic>)['plans_repriced']
          as int;
    } on DioException catch (error) {
      if (error.response?.statusCode == 422) return -1;
      rethrow;
    }
  }

  Future<({int unused, int redeemed})> cardCounts() async {
    final result = await http.get<Map<String, dynamic>>(
      '/admin/api/billing/cards',
    );
    final meta = result.data!['meta'] as Map<String, dynamic>;
    return (unused: meta['unused'] as int, redeemed: meta['redeemed'] as int);
  }

  Future<List<String>> generateCards({
    required int planId,
    required int count,
    required String batch,
  }) async {
    final result = await http.post<Map<String, dynamic>>(
      '/admin/api/billing/cards',
      data: {
        'plan_id': planId,
        'count': count,
        'batch': batch,
        '_token': await _csrf(),
      },
    );
    return ((result.data!['data'] as Map<String, dynamic>)['codes'] as List)
        .cast<String>();
  }

  /// Returns false when no account uses [email].
  Future<bool> grantPlan({
    required String email,
    required int planId,
    required String reference,
  }) async {
    try {
      await http.post<Map<String, dynamic>>(
        '/admin/api/billing/grants',
        data: {
          'email': email,
          'plan_id': planId,
          'reference': reference,
          '_token': await _csrf(),
        },
      );
      return true;
    } on DioException catch (error) {
      final data = error.response?.data;
      if (data is Map && data['code'] == 'user_not_found') return false;
      rethrow;
    }
  }

  @override
  bool get secureAuthenticationTransport {
    final url = http.options.baseUrl.isEmpty
        ? Uri.base
        : Uri.tryParse(http.options.baseUrl);
    return url != null &&
        (url.scheme == 'https' ||
            (kDebugMode &&
                url.scheme == 'http' &&
                {'127.0.0.1', 'localhost'}.contains(url.host)));
  }

  @override
  Future<AccountActionIssue?> accountAction(
    String path,
    Map<String, dynamic> data, {
    required String expectedStatus,
    Map<String, dynamic>? query,
  }) {
    if (!secureAuthenticationTransport) {
      return Future.value(AccountActionIssue.unavailable);
    }
    return performAccountAction(
      () => http.post<Map<String, dynamic>>(
        path,
        data: data,
        queryParameters: query,
      ),
      expectedStatus,
    );
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    if (!secureAuthenticationTransport) {
      throw StateError('HTTPS required');
    }
    final csrf = await http.get<Map<String, dynamic>>('/admin/auth/csrf');
    final result = await http.post<Map<String, dynamic>>(
      '/admin/auth/login',
      data: {
        'email': email,
        'password': password,
        '_token': csrf.data!['csrf_token'],
      },
    );
    return result.data!['data'] as Map<String, dynamic>;
  }

  /// The public Google web client id, or null when Google sign-in is off.
  Future<String?> googleWebClientId() async {
    try {
      final result = await http.get<Map<String, dynamic>>(
        '/api/v1/auth/social/config',
      );
      final google = (result.data?['data'] as Map?)?['google'];
      final id = google is Map ? google['web_client_id'] : null;
      return id is String && id.trim().isNotEmpty ? id.trim() : null;
    } catch (_) {
      return null;
    }
  }

  /// Opens an owner session from a Google ID token. The server only admits an
  /// existing admin account.
  Future<Map<String, dynamic>> loginWithGoogle(String idToken) async {
    if (!secureAuthenticationTransport) {
      throw StateError('HTTPS required');
    }
    final csrf = await http.get<Map<String, dynamic>>('/admin/auth/csrf');
    final result = await http.post<Map<String, dynamic>>(
      '/admin/auth/google',
      data: {'id_token': idToken, '_token': csrf.data!['csrf_token']},
    );
    return result.data!['data'] as Map<String, dynamic>;
  }

  @override
  Future<Map<String, dynamic>> currentUser() async {
    final result = await http.get<Map<String, dynamic>>('/admin/auth/me');
    return result.data!['data'] as Map<String, dynamic>;
  }

  @override
  Future<void> logout() async {
    final csrf = await http.get<Map<String, dynamic>>('/admin/auth/csrf');
    await http.post<void>(
      '/admin/auth/logout',
      data: {'_token': csrf.data!['csrf_token']},
    );
  }

  @override
  Future<List<ModelSummary>> modelCatalog() async {
    final response = await http.get<Map<String, dynamic>>('/admin/api/models');
    return (response.data!['data'] as List)
        .map((e) => ModelSummary.fromJson(e as Map<String, dynamic>))
        .toList();
  }

  @override
  Future<List<Map<String, dynamic>>> demoInvoices() async {
    final response = await http.get<Map<String, dynamic>>(
      '/admin/api/operations',
    );
    return (response.data!['data'] as List).cast<Map<String, dynamic>>();
  }
}
