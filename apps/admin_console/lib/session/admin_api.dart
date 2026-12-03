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
