import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../session/admin_api.dart';

typedef Json = Map<String, dynamic>;

/// One page of a server list, with any extra top-level fields (totals, summaries).
class PageResult {
  const PageResult({
    required this.items,
    this.page = 1,
    this.lastPage = 1,
    this.total = 0,
    this.extra = const {},
  });

  factory PageResult.fromJson(Json json) {
    final meta = (json['meta'] as Map?)?.cast<String, dynamic>() ?? const {};
    return PageResult(
      items: (json['data'] as List)
          .cast<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList(),
      page: (meta['page'] as num?)?.toInt() ?? 1,
      lastPage: (meta['last_page'] as num?)?.toInt() ?? 1,
      total: (meta['total'] as num?)?.toInt() ?? 0,
      extra: {
        for (final entry in json.entries)
          if (entry.key != 'data' && entry.key != 'meta')
            entry.key: entry.value,
      },
    );
  }

  final List<Json> items;
  final int page;
  final int lastPage;
  final int total;
  final Json extra;
}

/// A console action the server refused, with its machine code or first validation message.
class ConsoleFailure implements Exception {
  const ConsoleFailure({this.code, this.message, this.status});
  final String? code;
  final String? message;
  final int? status;

  static ConsoleFailure from(Object error) {
    if (error is ConsoleFailure) return error;
    if (error is DioException) {
      final data = error.response?.data;
      String? message;
      String? code;
      if (data is Map) {
        code = data['code'] as String?;
        final errors = data['errors'];
        if (errors is Map && errors.isNotEmpty) {
          final first = errors.values.first;
          message = first is List && first.isNotEmpty
              ? '${first.first}'
              : '$first';
        } else if (data['message'] is String) {
          message = data['message'] as String;
        }
      }
      return ConsoleFailure(
        code: code,
        message: message,
        status: error.response?.statusCode,
      );
    }
    return const ConsoleFailure();
  }
}

/// Owner console endpoints under /admin/api/console, sharing the admin cookie session.
class ConsoleApi {
  ConsoleApi(this.admin);
  final AdminApi admin;
  Dio get _http => admin.http;

  static const _base = '/admin/api/console';

  Future<String> _csrf() async {
    final csrf = await _http.get<Map<String, dynamic>>('/admin/auth/csrf');
    return csrf.data!['csrf_token'] as String;
  }

  Future<Json> _get(String path, [Map<String, dynamic>? query]) async {
    try {
      final result = await _http.get<Map<String, dynamic>>(
        '$_base$path',
        queryParameters: {
          for (final entry in (query ?? const {}).entries)
            if (entry.value != null && '${entry.value}'.isNotEmpty)
              entry.key: entry.value,
        },
      );
      return result.data!;
    } catch (error) {
      throw ConsoleFailure.from(error);
    }
  }

  Future<Json> _send(String method, String path, [Json data = const {}]) async {
    try {
      final result = await _http.request<Map<String, dynamic>>(
        '$_base$path',
        data: {...data, '_token': await _csrf()},
        options: Options(method: method),
      );
      return result.data ?? const {};
    } catch (error) {
      throw ConsoleFailure.from(error);
    }
  }

  Future<Json> overview() async => (await _get('/overview'))['data'] as Json;
  Future<Json> spend() async => (await _get('/spend'))['data'] as Json;

  Future<Json> nanoLiboPhotos({String? category}) async =>
      (await _get('/nano-libo/photos', {'category': category}))['data'] as Json;

  /// Sends one training picture for «نانو ليبو».
  Future<void> uploadNanoLiboPhoto({
    required String category,
    required String consent,
    String? note,
    required String name,
    required Uint8List bytes,
  }) async {
    try {
      await _http.post<Map<String, dynamic>>(
        '$_base/nano-libo/photos',
        data: FormData.fromMap({
          '_token': await _csrf(),
          'category': category,
          'consent': consent,
          if (note != null && note.isNotEmpty) 'note': note,
          'photo': MultipartFile.fromBytes(bytes, filename: name),
        }),
      );
    } catch (error) {
      throw ConsoleFailure.from(error);
    }
  }

  Future<void> deleteNanoLiboPhoto(int id) async =>
      _send('DELETE', '/nano-libo/photos/$id');

  /// The picture's address, for showing it with the admin session cookie.
  String nanoLiboPhotoUrl(int id) =>
      '${_http.options.baseUrl}$_base/nano-libo/photos/$id';

  /// Pictures customers agreed to share for training, by status.
  Future<PageResult> nanoLiboSamples({
    String status = 'pending',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/nano-libo/samples', {'status': status, 'page': page}),
  );

  Future<void> reviewNanoLiboSamples(
    List<int> ids, {
    required bool approve,
    String? reason,
  }) => _send('POST', '/nano-libo/samples/review', {
    'ids': ids,
    'decision': approve ? 'approve' : 'reject',
    'reason': reason,
  });

  String nanoLiboSampleUrl(int id) =>
      '${_http.options.baseUrl}$_base/nano-libo/samples/$id/picture';

  Future<Json> nanoLiboTraining() async =>
      (await _get('/nano-libo/training'))['data'] as Json;

  /// «درّب توا». [costUsd] is the price the owner saw; a paid run needs it.
  Future<void> startNanoLiboTraining(String engine, {num? costUsd}) => _send(
    'POST',
    '/nano-libo/training',
    {'engine': engine, 'cost_usd': ?costUsd},
  );

  Future<void> drawNanoLiboComparison(int id, num costUsd) =>
      _send('POST', '/nano-libo/versions/$id/compare', {'cost_usd': costUsd});

  Future<Json> nanoLiboVersion(int id) async =>
      (await _get('/nano-libo/versions/$id'))['data'] as Json;

  String nanoLiboVersionUrl(int id, int pair, String side) =>
      '${_http.options.baseUrl}$_base/nano-libo/versions/$id/pictures/$pair/$side';

  /// True when the pictures the owner picked were the new version's.
  Future<bool> chooseNanoLiboVersion(int id, String side) async =>
      ((await _send('POST', '/nano-libo/versions/$id/choose', {
            'side': side,
          }))['data']
          as Map)['approved'] ==
      true;

  Future<PageResult> users({
    String? search,
    String filter = 'all',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/users', {'search': search, 'filter': filter, 'page': page}),
  );

  Future<Json> user(int id) async => (await _get('/users/$id'))['data'] as Json;

  Future<void> suspendUser(int id, String reason) =>
      _send('POST', '/users/$id/suspend', {'reason': reason});
  Future<void> unsuspendUser(int id) => _send('POST', '/users/$id/unsuspend');
  Future<void> verifyUserEmail(int id) =>
      _send('POST', '/users/$id/verify-email');
  Future<int> revokeUserSessions(int id) async =>
      (((await _send('POST', '/users/$id/revoke-sessions'))['data']
                  as Json)['revoked']
              as num)
          .toInt();
  Future<void> sendPasswordReset(int id) =>
      _send('POST', '/users/$id/password-reset');
  Future<void> adjustUnits(int id, int units, String reason) =>
      _send('POST', '/users/$id/units', {'units': units, 'reason': reason});
  Future<void> cancelSubscription(
    int userId,
    int subscriptionId,
    String reason,
  ) => _send('POST', '/users/$userId/subscriptions/$subscriptionId/cancel', {
    'reason': reason,
  });

  Future<PageResult> conversations({
    String? search,
    int? userId,
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/conversations', {
      'search': search,
      'user_id': userId,
      'page': page,
    }),
  );

  Future<Json> conversation(int id) async =>
      (await _get('/conversations/$id'))['data'] as Json;

  Future<PageResult> requests({String status = 'all', int page = 1}) async =>
      PageResult.fromJson(
        await _get('/activity/requests', {'status': status, 'page': page}),
      );

  Future<PageResult> safetyReports({
    String status = 'open',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/reports', {'status': status, 'page': page}),
  );

  Future<PageResult> safetyEvents({int page = 1}) async =>
      PageResult.fromJson(await _get('/reports/events', {'page': page}));

  Future<void> resolveReport(int id, String action) =>
      _send('POST', '/reports/$id', {'action': action});

  Future<PageResult> errors({String status = 'open', int page = 1}) async =>
      PageResult.fromJson(
        await _get('/errors', {'status': status, 'page': page}),
      );

  Future<void> updateError(int id, String status, String note) =>
      _send('PUT', '/errors/$id', {'status': status, 'note': note});

  Future<PageResult> unmetRequests({
    String status = 'open',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/unmet', {'status': status, 'page': page}),
  );

  /// Teaches the assistant how to handle this kind of request; with
  /// [answerCustomers] it goes back to each waiting customer with a new answer.
  Future<Json> solveUnmet(String key, String how, bool answerCustomers) async =>
      (await _send('POST', '/unmet/solve', {
            'key': key,
            'how': how,
            'answer_customers': answerCustomers,
          }))['data']
          as Json;

  Future<void> dismissUnmet(String key) =>
      _send('POST', '/unmet/dismiss', {'key': key});

  Future<void> reopenUnmet(String key) =>
      _send('POST', '/unmet/reopen', {'key': key});

  Future<PageResult> auditLog({String? event, int page = 1}) async =>
      PageResult.fromJson(
        await _get('/activity/audit', {'event': event, 'page': page}),
      );

  Future<PageResult> subscriptions({
    String source = 'all',
    String state = 'all',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/sales/subscriptions', {
      'source': source,
      'state': state,
      'page': page,
    }),
  );

  Future<PageResult> cards({
    String? batch,
    String status = 'all',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/sales/cards', {
      'batch': batch,
      'status': status,
      'page': page,
    }),
  );

  Future<void> voidCard(int id) => _send('POST', '/sales/cards/$id/void');
  Future<int> voidBatch(String batch) async =>
      (((await _send('POST', '/sales/batches/void', {'batch': batch}))['data']
                  as Json)['voided']
              as num)
          .toInt();

  Future<PageResult> lypayRequests({
    String status = 'all',
    int page = 1,
  }) async => PageResult.fromJson(
    await _get('/lypay', {'status': status, 'page': page}),
  );

  /// The receipt picture, through the signed-in session only.
  Future<Uint8List> lypayReceipt(int id) async {
    try {
      final result = await _http.get<List<int>>(
        '$_base/lypay/$id/receipt',
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(result.data!);
    } catch (error) {
      throw ConsoleFailure.from(error);
    }
  }

  Future<void> approveLypay(int id) => _send('POST', '/lypay/$id/approve');
  Future<void> rejectLypay(int id, String reason) =>
      _send('POST', '/lypay/$id/reject', {'reason': reason});
  Future<Json> lypaySettings() async =>
      (await _get('/lypay/settings'))['data'] as Json;
  Future<Json> saveLypaySettings(Json settings) async =>
      (await _send('PUT', '/lypay/settings', settings))['data'] as Json;

  Future<Json> system() async => (await _get('/system'))['data'] as Json;

  Future<void> updateProfile(String name) =>
      _send('PUT', '/account/profile', {'name': name});
  Future<void> changePassword({
    required String current,
    required String password,
  }) => _send('PUT', '/account/password', {
    'current_password': current,
    'password': password,
    'password_confirmation': password,
  });
}
