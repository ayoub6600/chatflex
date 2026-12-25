library;

import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_models/shared_models.dart';

import 'src/tls_stub.dart' if (dart.library.io) 'src/tls_io.dart';

class ChatFlexApiClient {
  ChatFlexApiClient({required String baseUrl, Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(seconds: 60),
            ),
          ) {
    if (dio == null) trustServerRoots(_dio);
  }

  final Dio _dio;

  bool get secureAuthenticationTransport {
    final uri = Uri.tryParse(_dio.options.baseUrl);
    if (uri == null || uri.host.isEmpty) return false;
    return uri.scheme == 'https' ||
        (kDebugMode &&
            uri.scheme == 'http' &&
            const {'localhost', '127.0.0.1', '10.0.2.2'}.contains(uri.host));
  }

  void setToken(String? token) {
    if (token == null) {
      _dio.options.headers.remove('Authorization');
    } else {
      _dio.options.headers['Authorization'] = 'Bearer $token';
    }
  }

  Future<AccountActionIssue?> forgotPassword(String email, String locale) =>
      accountAction('/api/v1/auth/forgot-password', {
        'email': email,
        'locale': locale,
      }, expectedStatus: 'recovery_requested');

  Future<AccountActionIssue?> resetPassword(
    String email,
    String token,
    String password,
  ) => accountAction('/api/v1/auth/reset-password', {
    'email': email,
    'token': token,
    'password': password,
    'password_confirmation': password,
  }, expectedStatus: 'password_reset');

  Future<AccountActionIssue?> resendVerification(String locale) =>
      accountAction('/api/v1/auth/email/resend', {
        'locale': locale,
      }, expectedStatus: 'verification_requested');

  Future<AccountActionIssue?> verifyEmail(Map<String, String> proof) {
    if (!RegExp(r'^\d+$').hasMatch(proof['id'] ?? '') ||
        !RegExp(r'^[a-f0-9]{40}$').hasMatch(proof['hash'] ?? '') ||
        !RegExp(r'^\d+$').hasMatch(proof['expires'] ?? '') ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(proof['signature'] ?? '')) {
      return Future.value(AccountActionIssue.invalidLink);
    }
    return accountAction(
      '/api/v1/auth/email/verify/${proof['id']}/${proof['hash']}',
      {},
      expectedStatus: 'email_verified',
      query: {'expires': proof['expires'], 'signature': proof['signature']},
    );
  }

  /// Only fixed application endpoints are passed by account actions; never an email URL.
  @protected
  Future<AccountActionIssue?> accountAction(
    String path,
    Map<String, dynamic> data, {
    required String expectedStatus,
    Map<String, dynamic>? query,
  }) async {
    if (!secureAuthenticationTransport) return AccountActionIssue.unavailable;
    return performAccountAction(
      () => _dio.post<Map<String, dynamic>>(
        path,
        data: data,
        queryParameters: query,
      ),
      expectedStatus,
    );
  }

  @protected
  Future<AccountActionIssue?> performAccountAction(
    Future<Response<dynamic>> Function() action,
    String expectedStatus,
  ) async {
    try {
      final result = await action();
      final body = result.data;
      return body is Map &&
              body['data'] is Map &&
              body['data']['status'] == expectedStatus
          ? null
          : AccountActionIssue.network;
    } on DioException catch (error) {
      return switch (error.response?.statusCode) {
        503 || 426 => AccountActionIssue.unavailable,
        403 || 404 => AccountActionIssue.invalidLink,
        422 =>
          error.response?.data is Map &&
                  error.response?.data['code'] == 'invalid_recovery_link'
              ? AccountActionIssue.invalidLink
              : AccountActionIssue.invalidInput,
        429 => AccountActionIssue.rateLimited,
        401 => AccountActionIssue.signedOut,
        _ => AccountActionIssue.network,
      };
    } catch (_) {
      return AccountActionIssue.network;
    }
  }

  Future<Map<String, dynamic>> authenticate({
    required String email,
    required String password,
    required String deviceName,
    String? name,
  }) async {
    final register = name != null;
    final response = await _dio.post<Map<String, dynamic>>(
      register ? '/api/v1/auth/register' : '/api/v1/auth/login',
      data: {
        'email': email,
        'password': password,
        'device_name': deviceName,
        if (register) 'name': name,
        if (register) 'password_confirmation': password,
      },
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Public client ids for Continue with Google / Sign in with Apple, or null
  /// when the server cannot be reached securely.
  Future<Map<String, dynamic>?> socialSignInConfig() async {
    if (!secureAuthenticationTransport) return null;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/auth/social/config',
      );
      final data = response.data?['data'];
      return data is Map<String, dynamic> ? data : null;
    } catch (_) {
      return null;
    }
  }

  /// Exchanges a Google or Apple ID token for a ChatFlex session. The server
  /// verifies the token and links it to an existing account by email.
  Future<Map<String, dynamic>> authenticateWithProvider({
    required String provider,
    required String idToken,
    required String deviceName,
    String? nonce,
    String? name,
  }) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/auth/social',
        data: {
          'provider': provider,
          'id_token': idToken,
          'device_name': deviceName,
          if (nonce != null) 'nonce': nonce,
          if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
        },
      );
      return response.data!['data'] as Map<String, dynamic>;
    } on DioException catch (error) {
      final data = error.response?.data;
      throw SocialSignInFailure(
        data is Map && data['code'] is String
            ? data['code'] as String
            : 'network',
      );
    }
  }

  Future<Map<String, dynamic>> currentUser() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/auth/me');
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> logout() async {
    await _dio.post<void>('/api/v1/auth/logout');
  }

  /// Deletes this account and all its data on the server, for good.
  Future<void> deleteAccount() async {
    await _dio.delete<void>('/api/v1/account', data: {'confirm': 'DELETE'});
  }

  Future<Map<String, dynamic>> usage() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/usage');
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// The dinar plans customers can buy, cheapest first.
  Future<List<Map<String, dynamic>>> customerPlans() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/plans',
    );
    return (response.data!['data'] as List).cast<Map<String, dynamic>>();
  }

  /// «سوق اليوم»: dollar, gold per gram and fuel prices (no sign-in needed).
  Future<Map<String, dynamic>> market() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/market');
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «مهامي»: background tasks (newest first) and today's limit in `meta`.
  Future<Map<String, dynamic>> agentTasks() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/tasks');
    return response.data!;
  }

  /// Starts a background task. Throws [DioException] 429 `daily_limit` or
  /// 422 `too_many_open`.
  Future<Map<String, dynamic>> startAgentTask(String goal) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/tasks',
      data: {'goal': goal},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Yes or no to the form a waiting task wants to send.
  Future<Map<String, dynamic>> answerAgentTask(int id, bool approve) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/tasks/$id/answer',
      data: {'approve': approve},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> cancelAgentTask(int id) async {
    await _dio.delete<void>('/api/v1/tasks/$id');
  }

  /// The customer's price alerts, newest first.
  Future<List<Map<String, dynamic>>> priceAlerts() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/market/alerts',
    );
    return (response.data!['data'] as List).cast<Map<String, dynamic>>();
  }

  /// "Tell me when [item] reaches [threshold]" (item: usd, gold24, gold21,
  /// gold18). Throws [DioException] 422 with `same_as_now`,
  /// `too_many_alerts`, `invalid_price` or `price_unavailable`.
  Future<Map<String, dynamic>> addPriceAlert(
    String item,
    String threshold,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/market/alerts',
      data: {'item': item, 'threshold': threshold},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Turns a fired alert on again.
  Future<Map<String, dynamic>> rearmPriceAlert(int id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/market/alerts/$id/rearm',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> deletePriceAlert(int id) async {
    await _dio.delete<void>('/api/v1/market/alerts/$id');
  }

  /// «مصاريفي»: one month of expenses (month as "2026-12"; null = this one).
  Future<Map<String, dynamic>> expenses({String? month}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/expenses',
      queryParameters: {if (month != null) 'month': month},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Reads a receipt photo into a saved expense (costs one message).
  /// Throws [DioException] 422 `receipt_unreadable` when the total is unclear.
  Future<Map<String, dynamic>> addReceipt(Uint8List photo) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/expenses/receipt',
      data: FormData.fromMap({
        'photo': MultipartFile.fromBytes(photo, filename: 'receipt.jpg'),
      }),
      options: Options(receiveTimeout: const Duration(seconds: 90)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Adds an expense by hand, or fixes one ([id] given). Amount is typed
  /// dinars ("12.5").
  Future<Map<String, dynamic>> saveExpense({
    int? id,
    String? amount,
    String? category,
    String? merchant,
    String? note,
    String? spentOn,
  }) async {
    final body = {
      if (amount != null) 'amount': amount,
      if (category != null) 'category': category,
      if (merchant != null) 'merchant': merchant,
      if (note != null) 'note': note,
      if (spentOn != null) 'spent_on': spentOn,
    };
    final response = id == null
        ? await _dio.post<Map<String, dynamic>>('/api/v1/expenses', data: body)
        : await _dio.patch<Map<String, dynamic>>(
            '/api/v1/expenses/$id',
            data: body,
          );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> deleteExpense(int id) async {
    await _dio.delete<void>('/api/v1/expenses/$id');
  }

  /// Sets the monthly budget in dinars (empty removes it); returns this month.
  Future<Map<String, dynamic>> setExpenseBudget(String amount) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/api/v1/expenses/budget',
      data: {'amount': amount},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> wallet() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/wallet',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Plans received and payments still pending or refused, newest first.
  Future<List<Map<String, dynamic>>> billingHistory() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/history',
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// Where the messages went: use per day and per kind, and the latest
  /// movements (plans received, messages spent, refunds).
  Future<Map<String, dynamic>> ledger() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/ledger',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «أخطبوطي»: the customer's own octopus (name, colour, clothes…).
  Future<Map<String, dynamic>> octopus() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/octopus');
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> saveOctopus(Map<String, dynamic> look) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/api/v1/octopus',
      data: look,
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Saves this phone's Apple push token for notifications.
  Future<void> registerPushDevice(
    String token, {
    required String environment,
    required String locale,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/devices',
      data: {'token': token, 'environment': environment, 'locale': locale},
    );
  }

  /// Whether this account gets the Gemini Live call. Null on any error, so
  /// the app keeps the classic voice mode.
  Future<bool> liveCallAvailable() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/live/config',
      );
      return response.data?['data']?['available'] == true;
    } catch (_) {
      return false;
    }
  }

  /// A locked single-use token for one live call: session_id, token, ws_url,
  /// setup (send it to Google exactly as is) and max_seconds. With
  /// [translate] (a language code such as `tr`) the octopus is a live
  /// interpreter between Libyan Arabic and that language.
  Future<Map<String, dynamic>> startLiveCall({
    String? voice,
    String? translate,
    String? mode,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/sessions',
      data: {'voice': ?voice, 'translate': ?translate, 'mode': ?mode},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// The octopus does something during a live call (memory, chat note,
  /// prices, an order…). [heard] is the person's last words: an order goes
  /// through only after a clear yes.
  Future<Map<String, dynamic>> liveTool(
    int sessionId,
    String name,
    Map<String, dynamic> args, {
    String heard = '',
    bool canLocate = false,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/sessions/$sessionId/tool',
      data: {
        'name': name,
        'args': args,
        'heard': heard,
        if (canLocate) 'can_locate': true,
      },
    );
    return Map<String, dynamic>.from(response.data!['data'] as Map);
  }

  /// A new connection for a call that is still going (Google ends each one
  /// after about 10 minutes): same setup, with the resumption handle.
  Future<Map<String, dynamic>> resumeLiveCall(
    int sessionId,
    String handle,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/sessions/$sessionId/resume',
      data: {'handle': handle},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// The owner asked the octopus to remember something during a live call.
  Future<void> rememberInLiveCall(int sessionId, String text) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/sessions/$sessionId/remember',
      data: {'text': text},
    );
  }

  /// The call ended: talk time and what both sides said.
  Future<void> endLiveCall(
    int sessionId, {
    required int seconds,
    List<Map<String, String>> transcript = const [],
    Map<String, Object?> usage = const {},
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/sessions/$sessionId/end',
      data: {
        'seconds': seconds,
        if (transcript.isNotEmpty) 'transcript': transcript,
        if (usage.isNotEmpty) 'usage': usage,
      },
    );
  }

  /// Stops notifications to this phone (on sign-out).
  Future<void> forgetPushDevice(String token) async {
    await _dio.delete<void>('/api/v1/devices', data: {'token': token});
  }

  /// Your invite code and how many friends joined with it.
  Future<Map<String, dynamic>> referral() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/referral');
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Enters the code of the friend who invited you. Returns null when it
  /// worked, or the server's reason (such as `referral_unknown`).
  Future<String?> joinReferral(String code) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/referral',
      data: {'code': code},
      options: Options(
        validateStatus: (status) => status == 201 || status == 422,
      ),
    );
    return response.statusCode == 201
        ? null
        : (response.data?['code'] as String? ?? 'failed');
  }

  /// Applies a recharge card. Returns the updated wallet, or null when the
  /// card number is not valid or was already used.
  Future<Map<String, dynamic>?> redeemCard(String code) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/billing/redeem',
        data: {'code': code},
      );
      return response.data!['data'] as Map<String, dynamic>;
    } on DioException catch (error) {
      final data = error.response?.data;
      if (error.response?.statusCode == 422 &&
          data is Map &&
          data['code'] == 'card_unavailable') {
        return null;
      }
      rethrow;
    }
  }

  /// Whether plans can be bought with a bank card (Moamalat) right now.
  Future<bool> cardPaymentAvailable() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/card/options',
    );
    return (response.data!['data'] as Map)['moamalat'] == true;
  }

  /// Starts a bank-card payment for a plan. The result holds `payment_url`,
  /// the secure page to open, and `id` to follow the payment. Null when card
  /// payment isn't available for this plan.
  Future<Map<String, dynamic>?> startCardPayment(String planCode) async {
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/billing/card',
        data: {'plan': planCode},
      );
      return response.data!['data'] as Map<String, dynamic>;
    } on DioException catch (error) {
      if (error.response?.statusCode == 422) return null;
      rethrow;
    }
  }

  /// The payment's status, checked with the bank by the server. `paid` is
  /// true once the plan is active; `wallet` is the updated wallet.
  Future<Map<String, dynamic>> cardPaymentStatus(String id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/card/$id',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Paying by bank transfer (LYPay): the account to transfer to and the
  /// customer's open or last request.
  Future<Map<String, dynamic>> lypay() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/billing/lypay',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Sends the transfer receipt for a plan. Returns the request; throws
  /// [DioException] with code `open_request_exists` or `invalid_receipt`.
  Future<Map<String, dynamic>> sendLypayReceipt({
    required String planCode,
    required Uint8List receipt,
    required String filename,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/billing/lypay',
      data: FormData.fromMap({
        'plan': planCode,
        'receipt': MultipartFile.fromBytes(receipt, filename: filename),
      }),
    );
    return (response.data!['data'] as Map<String, dynamic>)['request']
        as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> conversations({String? query}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations',
      queryParameters: query == null ? null : {'q': query},
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// Renames, pins or changes the octopus personality of a chat.
  Future<void> updateConversation(
    int id, {
    String? title,
    bool? pinned,
    String? persona,

    /// A folder name; an empty string takes the chat out of its folder.
    String? folder,
  }) async {
    await _dio.patch<Map<String, dynamic>>(
      '/api/v1/conversations/$id',
      data: {
        'title': ?title,
        'pinned': ?pinned,
        'persona': ?persona,
        'folder': ?folder,
      },
    );
  }

  /// The reply saved something to «ذاكرتي»: the app shows a small note.
  static void _markRemembered(
    List<Map<String, dynamic>> messages,
    Object? meta,
  ) {
    final saved = meta is Map ? meta['remembered'] : null;
    if (saved is int && saved > 0 && messages.isNotEmpty) {
      messages.last = {...messages.last, 'remembered': saved};
    }
    // Free deep thinking used up today: answered normally, and the app says so.
    if (meta is Map && meta['deep'] == 'limit' && messages.isNotEmpty) {
      messages.last = {...messages.last, 'deep_limit': true};
    }
  }

  /// «ذاكرتي»: whether long memory is on, what the octopus knows, and a
  /// warm question waiting for the next new chat (`opener`).
  Future<Map<String, dynamic>> memory() => _memory(_dio.get('/api/v1/memory'));

  Future<Map<String, dynamic>> setMemoryEnabled(bool enabled) =>
      _memory(_dio.patch('/api/v1/memory', data: {'enabled': enabled}));

  Future<Map<String, dynamic>> addMemory(String content) =>
      _memory(_dio.post('/api/v1/memory/items', data: {'content': content}));

  Future<Map<String, dynamic>> editMemory(int id, String content) => _memory(
    _dio.patch('/api/v1/memory/items/$id', data: {'content': content}),
  );

  Future<Map<String, dynamic>> deleteMemory(int id) =>
      _memory(_dio.delete('/api/v1/memory/items/$id'));

  Future<Map<String, dynamic>> clearMemory() =>
      _memory(_dio.delete('/api/v1/memory/items'));

  Future<Map<String, dynamic>> _memory(
    Future<Response<dynamic>> request,
  ) async {
    final response = await request;
    return ((response.data as Map)['data'] as Map).cast<String, dynamic>();
  }

  /// «ساعد ليبو يتعلّم من صوري»: off until the customer turns it on.
  Future<Map<String, dynamic>> trainingConsent() =>
      _memory(_dio.get('/api/v1/training-consent'));

  /// Turning it off also deletes the pictures collected so far.
  Future<Map<String, dynamic>> setTrainingConsent(bool enabled) =>
      _memory(_dio.put('/api/v1/training-consent', data: {'enabled': enabled}));

  /// Removes a chat from the list.
  Future<void> deleteConversation(int id) async {
    await _dio.delete<void>('/api/v1/conversations/$id');
  }

  Future<int> createConversation(
    String title, {
    required String requestKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations',
      data: {'title': title, 'request_key': requestKey},
    );
    return (response.data!['data'] as Map<String, dynamic>)['id'] as int;
  }

  /// Saves a question the phone answered by itself with no internet.
  /// Nothing is charged; the same [requestKey] is safe to send again.
  Future<List<Map<String, dynamic>>> syncOfflineReply(
    int id, {
    required String content,
    required String reply,
    required String requestKey,
    required String model,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$id/offline-sync',
      data: {
        'content': content,
        'reply': reply,
        'request_key': requestKey,
        'model': model,
      },
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// «شارك الدردشة»: a link to this chat as it is now. Sharing again moves
  /// the same link forward to the newest message.
  Future<String> shareConversation(int id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$id/share',
    );
    return (response.data!['data'] as Map<String, dynamic>)['url'] as String;
  }

  /// Stops the chat's link: it no longer opens.
  Future<void> stopSharingConversation(int id) async {
    await _dio.delete<void>('/api/v1/conversations/$id/share');
  }

  /// Continues a friend's shared chat: a copy becomes one of this account's
  /// chats (the same one when opened again). Returns its id.
  Future<int> continueSharedConversation(String token) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/shared/$token/continue',
    );
    return (response.data!['data'] as Map<String, dynamic>)['id'] as int;
  }

  Future<List<Map<String, dynamic>>> conversationMessages(int id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations/$id',
    );
    return ((response.data!['data'] as Map<String, dynamic>)['messages']
            as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// A visitor's message (no account): free models, nothing saved.
  /// [history] is the last lines of this chat, oldest first.
  Future<String> guestMessage(
    String content, {
    List<Map<String, String>> history = const [],
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/guest/messages',
      data: {'content': content, 'history': history},
    );
    return (response.data!['data'] as Map<String, dynamic>)['reply'] as String;
  }

  Future<List<Map<String, dynamic>>> sendMessage(
    int id,
    String content, {
    required String requestKey,
    bool voice = false,
    String? persona,
    String? studySubject,
    String? studyGrade,
    String? level,
    bool search = false,
    Uint8List? photo,
    String photoName = 'photo.jpg',
    Uint8List? document,
    String? documentName,
    String? lens,
    bool tools = true,
    int? opener,
    void Function(String text)? onText,
    void Function()? onThinking,
    bool deep = false,
    void Function(String thoughts)? onThought,
    bool canLocate = false,
  }) async {
    final fields = <String, dynamic>{
      if (deep) 'deep': true,
      if (canLocate) 'can_locate': true,
      if (photo != null) 'lens': ?lens,
      if (search) 'search': true,
      if (!tools) 'tools': false,
      'content': content,
      'request_key': requestKey,
      if (voice) 'mode': 'voice',
      'persona': ?persona,
      'study_subject': ?studySubject,
      'study_grade': ?studyGrade,
      'level': ?level,
      'opener': ?opener,
    };
    if (onText != null && photo == null && document == null) {
      final streamed = await _streamMessage(
        id,
        fields,
        onText,
        onThinking: onThinking,
        onThought: onThought,
      );
      if (streamed != null) return streamed;
    }
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$id/messages',
      data: photo == null && document == null
          ? fields
          : FormData.fromMap({
              ...fields,
              if (photo != null)
                'image': MultipartFile.fromBytes(photo, filename: photoName),
              if (document != null)
                'document': MultipartFile.fromBytes(
                  document,
                  filename: documentName ?? 'file',
                ),
            }),
      // A file to read is a hard ask: the model thinks first, which takes longer.
      options: Options(receiveTimeout: const Duration(seconds: 150)),
    );
    final messages = (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .toList();
    // An order a linked app prepared, waiting for the person's «تأكيد».
    final meta = response.data!['meta'];
    _markRemembered(messages, meta);
    final quote = meta is Map ? meta['quote'] : null;
    if (quote is Map && messages.isNotEmpty) {
      messages.last = {
        ...messages.last,
        'quote': quote.cast<String, dynamic>(),
      };
    }
    return messages;
  }

  /// The reply as the model writes it ([onText] gets the text so far), then
  /// the saved messages. Null when the server has no live endpoint yet.
  Future<List<Map<String, dynamic>>?> _streamMessage(
    int id,
    Map<String, dynamic> fields,
    void Function(String text) onText, {
    void Function()? onThinking,
    void Function(String thoughts)? onThought,
  }) async {
    final path = '/api/v1/conversations/$id/messages/stream';
    final Response<ResponseBody> response;
    try {
      response = await _dio.post<ResponseBody>(
        path,
        data: fields,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Accept': 'text/event-stream'},
          // A thinking reply can be quiet for a while; the server pings meanwhile.
          receiveTimeout: const Duration(seconds: 150),
        ),
      );
    } on DioException catch (error) {
      if (error.response?.statusCode == 404 ||
          error.response?.statusCode == 405) {
        return null;
      }
      rethrow;
    }
    var text = '';
    var thoughts = '';
    var event = '';
    var pending = '';
    Map<String, dynamic>? done;
    final lines = response.data!.stream.cast<List<int>>().transform(
      const Utf8Decoder(allowMalformed: true),
    );
    await for (final chunk in lines) {
      pending += chunk;
      int cut;
      while ((cut = pending.indexOf('\n')) >= 0) {
        final line = pending.substring(0, cut).trimRight();
        pending = pending.substring(cut + 1);
        if (line.startsWith('event:')) {
          event = line.substring(6).trim();
        } else if (line.startsWith('data:')) {
          final data = jsonDecode(line.substring(5).trim());
          if (event == 'delta' && data is Map && data['delta'] is String) {
            text += data['delta'] as String;
            onText(text);
          } else if (event == 'thinking') {
            if (text.isEmpty) onThinking?.call();
          } else if (event == 'thought' &&
              data is Map &&
              data['thought'] is String) {
            // «تفكير عميق»: what the model is thinking, shown live.
            thoughts += data['thought'] as String;
            if (text.isEmpty) onThought?.call(thoughts);
          } else if (event == 'reset') {
            text = '';
            thoughts = '';
            onText('');
            onThought?.call('');
          } else if (event == 'done' && data is Map) {
            done = data.cast<String, dynamic>();
          }
        }
      }
    }
    if (done == null) {
      throw DioException(
        requestOptions: response.requestOptions,
        type: DioExceptionType.connectionError,
        message: 'The reply stream ended early.',
      );
    }
    final status = (done['status'] as num?)?.toInt() ?? 500;
    final body = done['body'];
    if (status >= 400) {
      throw DioException(
        requestOptions: response.requestOptions,
        type: DioExceptionType.badResponse,
        response: Response<dynamic>(
          requestOptions: response.requestOptions,
          statusCode: status,
          data: body,
        ),
      );
    }
    final map = (body as Map).cast<String, dynamic>();
    final messages = (map['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>()
        .toList();
    final meta = map['meta'];
    _markRemembered(messages, meta);
    final quote = meta is Map ? meta['quote'] : null;
    if (quote is Map && messages.isNotEmpty) {
      messages.last = {
        ...messages.last,
        'quote': quote.cast<String, dynamic>(),
      };
    }
    return messages;
  }

  /// Something went wrong on the phone: sent quietly for the owner's
  /// «الأخطاء» page. Never throws.
  Future<void> reportError({
    required String kind,
    String? code,
    String? message,
    String? platform,
    String? appVersion,
    Map<String, Object?> context = const {},
  }) async {
    try {
      await _dio.post<void>(
        '/api/v1/app-errors',
        data: {
          'kind': kind,
          'code': ?code,
          'message': ?message,
          'platform': ?platform,
          'app_version': ?appVersion,
          if (context.isNotEmpty) 'context': context,
        },
        options: Options(receiveTimeout: const Duration(seconds: 10)),
      );
    } catch (_) {}
  }

  /// The devices signed in to this account.
  Future<List<Map<String, dynamic>>> sessions() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/auth/sessions',
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  Future<void> endSession(int id) =>
      _dio.delete<void>('/api/v1/auth/sessions/$id');

  Future<void> endOtherSessions() =>
      _dio.post<void>('/api/v1/auth/sessions/others');

  /// Our own apps (Otlop, Taxista, GoalMaster, FaceCar) and whether each is
  /// linked, available to link, or coming soon.
  Future<List<Map<String, dynamic>>> linkedApps() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/links');
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// The page in the other app where the person agrees to link it.
  /// The consent page on the web, plus the partner's own phone app screen
  /// where it has one (try that first).
  Future<({String url, String? appUrl})> startLink(String app) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/links/$app',
    );
    final data = response.data!['data'] as Map<String, dynamic>;
    final appUrl = data['app_url'];
    return (
      url: data['url'] as String,
      appUrl: appUrl is String && appUrl.isNotEmpty ? appUrl : null,
    );
  }

  /// The same trip priced again with another ride type.
  Future<Map<String, dynamic>> requote(int quote, String rideType) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/links/quotes/$quote/requote',
      data: {'ride_type': rideType},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// A short-lived page where the phone shares its current location once.
  Future<String> locationLink() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/location/link',
    );
    return (response.data!['data'] as Map)['url'] as String;
  }

  /// Whether that location has arrived.
  Future<bool> locationReady() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/location');
    return (response.data!['data'] as Map)['ready'] == true;
  }

  /// The price card of an order that was waiting for the location.
  Future<Map<String, dynamic>> locateQuote(int quote) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/links/quotes/$quote/locate',
      options: Options(receiveTimeout: const Duration(seconds: 45)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Keeps a place in the linked app's own favorites («البيت»، «الخدمة»).
  Future<void> savePlace(
    String app, {
    required String name,
    required String text,
    required double lat,
    required double lng,
  }) async {
    await _dio.post<void>(
      '/api/v1/links/$app/places',
      data: {'name': name, 'text': text, 'lat': lat, 'lng': lng},
    );
  }

  Future<void> unlink(String app) async {
    await _dio.delete<void>('/api/v1/links/$app');
  }

  /// Adds the shop's own number to ChatFlex's WhatsApp account; Meta then
  /// sends a code to it ([method] is `SMS` or `VOICE`).
  /// ChatFlex on Windows checks in and picks up jobs the assistant queued.
  Future<List<Map<String, dynamic>>> desktopHello({
    required String machine,
    List<Map<String, dynamic>> found = const [],
    String? schema,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/desktop/hello',
      data: {'machine': machine, 'found': found, 'schema': ?schema},
    );
    final jobs = response.data!['data']['jobs'] as List<dynamic>;
    return jobs.cast<Map<String, dynamic>>();
  }

  /// Stops what the computer is doing for this account.
  Future<void> desktopCancel() async {
    await _dio.post<Map<String, dynamic>>('/api/v1/desktop/jobs/cancel');
  }

  /// One look at the screen; the next actions back.
  Future<Map<String, dynamic>> desktopStep(
    int job,
    Map<String, dynamic> screen,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/desktop/jobs/$job/step',
      data: screen,
      options: Options(receiveTimeout: const Duration(seconds: 120)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> desktopFinish(
    int job, {
    required bool ok,
    String? summary,
    String? image,
    String? sent,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/desktop/jobs/$job/finish',
      data: {'ok': ok, 'summary': ?summary, 'image': ?image, 'sent': ?sent},
    );
  }

  Future<Map<String, dynamic>> whatsappAddNumber({
    required String cc,
    required String number,
    required String name,
    String method = 'SMS',
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/whatsapp/number',
      data: {'cc': cc, 'number': number, 'name': name, 'method': method},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> whatsappVerifyNumber(String code) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/whatsapp/number/verify',
      data: {'code': code},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// The shop's customer chats on [channel] (`whatsapp` for now), newest first.
  Future<List<Map<String, dynamic>>> inboxConversations(String channel) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/$channel/conversations',
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  /// One customer's messages, plus whether the free reply window is open.
  Future<Map<String, dynamic>> inboxMessages(
    String channel,
    String customer,
  ) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/$channel/conversations/$customer',
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> inboxSendText(
    String channel,
    String customer,
    String text,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/$channel/conversations/$customer/text',
      data: {'text': text},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// A recorded voice note: OGG/Opus shows as a WhatsApp voice message,
  /// M4A (iPhone) as an audio clip.
  Future<Map<String, dynamic>> inboxSendVoice(
    String channel,
    String customer,
    List<int> audio, {
    bool ogg = true,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/$channel/conversations/$customer/voice',
      data: FormData.fromMap({
        'audio': MultipartFile.fromBytes(
          audio,
          filename: ogg ? 'voice.ogg' : 'voice.m4a',
          contentType: DioMediaType('audio', ogg ? 'ogg' : 'mp4'),
        ),
      }),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// A reply draft from the assistant. It is never sent by itself.
  Future<String> inboxSuggest(
    String channel,
    String customer, {
    String? hint,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/$channel/conversations/$customer/suggest',
      data: {if (hint != null && hint.isNotEmpty) 'hint': hint},
    );
    return (response.data!['data'] as Map<String, dynamic>)['text'] as String;
  }

  /// «وضع الدراسة»: subjects, the student's numbers, recent summaries and exams.
  Future<Map<String, dynamic>> studyOverview() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/study');
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// A new practice exam on [topic], on a summary ([noteId]) or on past
  /// [mistakes]. The right answers come only after [studySubmitQuiz].
  Future<Map<String, dynamic>> studyCreateQuiz({
    required String subject,
    String? grade,
    String? topic,
    int? noteId,
    int? bankPaperId,
    bool mistakes = false,
    String difficulty = 'medium',
    int count = 10,
    bool simulator = false,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/quizzes',
      data: {
        if (simulator) 'mode': 'exam',
        'subject': subject,
        'grade': ?grade,
        if (topic != null && topic.trim().isNotEmpty) 'topic': topic.trim(),
        'note_id': ?noteId,
        'bank_paper_id': ?bankPaperId,
        if (mistakes) 'mistakes': true,
        'difficulty': difficulty,
        'count': count,
      },
      options: Options(receiveTimeout: const Duration(seconds: 120)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyQuiz(int id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/quizzes/$id',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studySubmitQuiz(
    int id,
    List<int?> answers, {
    int? seconds,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/quizzes/$id/answers',
      data: {'answers': answers, 'seconds': ?seconds},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «لخّصلي الملزمة»: photos of pages (up to 6), a PDF/Word file, or text.
  Future<Map<String, dynamic>> studyCreateNote({
    required String subject,
    String? grade,
    List<Uint8List> photos = const [],
    String? text,
    Uint8List? document,
    String? documentName,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/notes',
      data: FormData.fromMap({
        'subject': subject,
        'grade': ?grade,
        if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
        for (var i = 0; i < photos.length; i++)
          'photos[$i]': MultipartFile.fromBytes(
            photos[i],
            filename: 'page${i + 1}.jpg',
          ),
        if (document != null)
          'document': MultipartFile.fromBytes(
            document,
            filename: documentName ?? 'file.pdf',
          ),
      }),
      options: Options(receiveTimeout: const Duration(seconds: 150)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyNote(int id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/notes/$id',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «صحّحلي ورقتي»: photos of the question and the student's written answer.
  Future<Map<String, dynamic>> studyMarkPaper({
    required String subject,
    String? grade,
    required List<Uint8List> photos,
    String? question,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/papers',
      data: FormData.fromMap({
        'subject': subject,
        'grade': ?grade,
        if (question != null && question.trim().isNotEmpty)
          'question': question.trim(),
        for (var i = 0; i < photos.length; i++)
          'photos[$i]': MultipartFile.fromBytes(
            photos[i],
            filename: 'paper${i + 1}.jpg',
          ),
      }),
      options: Options(receiveTimeout: const Duration(seconds: 150)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyPaper(int id) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/papers/$id',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «الحفظ الذكي»: the flash cards due now.
  Future<List<Map<String, dynamic>>> studyDueCards() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/cards',
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }

  Future<void> studyReviewCard(int id, {required bool knew}) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/cards/$id/review',
      data: {'knew': knew},
    );
  }

  /// «خطة المذاكرة»: null when the student has none yet.
  Future<Map<String, dynamic>?> studyPlan() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/study/plan');
    return response.data!['data'] as Map<String, dynamic>?;
  }

  Future<Map<String, dynamic>> studyCreatePlan({
    required String examDate,
    required List<String> subjects,
    String? grade,
    int perDay = 2,
    int remindHour = 18,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/plan',
      data: {
        'exam_date': examDate,
        'subjects': subjects,
        'grade': ?grade,
        'per_day': perDay,
        'remind_hour': remindHour,
      },
      options: Options(receiveTimeout: const Duration(seconds: 120)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyMarkPlanDay(int index, bool done) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/study/plan/days/$index',
      data: {'done': done},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> studyDeletePlan() async {
    await _dio.delete<Map<String, dynamic>>('/api/v1/study/plan');
  }

  /// The student's nickname, city and school for challenges and the honour board.
  Future<Map<String, dynamic>> studyProfile() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/profile',
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> studySaveProfile({
    required String nickname,
    String? city,
    String? school,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/api/v1/study/profile',
      data: {'nickname': nickname, 'city': ?city, 'school': ?school},
    );
    return response.data!;
  }

  /// [scope] is `all`, `city` or `school`.
  Future<Map<String, dynamic>> studyLeaderboard(String scope) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/leaderboard',
      queryParameters: {'scope': scope},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyCreateChallenge(int quizId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/challenges',
      data: {'quiz_id': quizId},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyChallenge(String code) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/challenges/$code',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Joins a friend's challenge: returns `quiz_id` (the student's own copy).
  Future<Map<String, dynamic>> studyJoinChallenge(String code) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/challenges/$code/join',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> studyParentCode() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/parent-code',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> studyGuardians() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/guardians',
    );
    return (response.data!['data'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> studyRemoveGuardian(int id) async {
    await _dio.delete<Map<String, dynamic>>('/api/v1/study/guardians/$id');
  }

  /// The parent's dashboard: each child's week.
  Future<List<Map<String, dynamic>>> studyChildren() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/study/children',
    );
    return (response.data!['data'] as List).cast<Map<String, dynamic>>();
  }

  Future<List<Map<String, dynamic>>> studyAddChild(String code) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/children',
      data: {'code': code},
    );
    return (response.data!['data'] as List).cast<Map<String, dynamic>>();
  }

  Future<void> studyRemoveChild(int id) async {
    await _dio.delete<Map<String, dynamic>>('/api/v1/study/children/$id');
  }

  /// Study mode's simpler JSON calls (the past-paper bank, teachers and
  /// lessons, and the owner's checks): [path] under `/api/v1/study`; returns
  /// the response's `data`.
  Future<dynamic> study(String method, String path, {Object? body}) async {
    final response = await _dio.request<Map<String, dynamic>>(
      '/api/v1/study$path',
      data: body,
      options: Options(
        method: method,
        receiveTimeout: const Duration(seconds: 150),
      ),
    );
    return response.data!['data'];
  }

  /// Owner: adds a real past paper (photos, a file or text) as a draft.
  Future<Map<String, dynamic>> studyAddBankPaper({
    required String subject,
    required String grade,
    String? track,
    required int year,
    required String session,
    required String source,
    List<Uint8List> photos = const [],
    String? text,
    Uint8List? document,
    String? documentName,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/admin/bank',
      data: FormData.fromMap({
        'subject': subject,
        'grade': grade,
        'track': ?track,
        'year': year,
        'session': session,
        'source': source,
        if (text != null && text.trim().isNotEmpty) 'text': text.trim(),
        for (var i = 0; i < photos.length; i++)
          'photos[$i]': MultipartFile.fromBytes(
            photos[i],
            filename: 'page${i + 1}.jpg',
          ),
        if (document != null)
          'document': MultipartFile.fromBytes(
            document,
            filename: documentName ?? 'paper.pdf',
          ),
      }),
      options: Options(receiveTimeout: const Duration(seconds: 150)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Voice typing: which strong engine this account gets (null = the phone's own),
  /// whether the final fixing pass is on, and seconds left today.
  Future<Map<String, dynamic>> dictationConfig() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/dictation',
      options: Options(receiveTimeout: const Duration(seconds: 8)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// One spoken phrase (WAV) to text. [before] is what is already written.
  /// [partial] is an early look while the phrase is still being spoken.
  Future<String> dictationTranscribe(
    Uint8List wav, {
    String language = 'ar',
    String before = '',
    bool partial = false,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/dictation/transcribe',
      data: FormData.fromMap({
        'audio': MultipartFile.fromBytes(wav, filename: 'phrase.wav'),
        'language': language,
        if (before.isNotEmpty)
          'before': before.length > 600
              ? before.substring(before.length - 600)
              : before,
        if (partial) 'partial': '1',
      }),
      options: Options(
        sendTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 25),
      ),
    );
    return (response.data!['data'] as Map<String, dynamic>)['text']
            as String? ??
        '';
  }

  /// The pass after ✓: fixed text and the words it still doubts.
  Future<({String text, List<String> unsure})> dictationPolish(
    String text, {
    String phone = '',
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/dictation/polish',
      data: {'text': text, if (phone.isNotEmpty) 'phone': phone},
      options: Options(receiveTimeout: const Duration(seconds: 25)),
    );
    final data = response.data!['data'] as Map<String, dynamic>;
    return (
      text: data['text'] as String? ?? text,
      unsure: (data['unsure'] as List? ?? const [])
          .whereType<String>()
          .toList(),
    );
  }

  /// The customer fixed a dictated word: the owner may teach it to everyone.
  Future<void> dictationLearn(String heard, String written) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/dictation/learn',
      data: {'heard': heard, 'written': written},
    );
  }

  /// «لخّصلي المحاضرة»: a recorded lecture becomes a summary with cards.
  Future<Map<String, dynamic>> studyCreateLecture({
    required String subject,
    required Uint8List audio,
    required String fileName,
    required int seconds,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/lectures',
      data: FormData.fromMap({
        'subject': subject,
        'seconds': seconds,
        'audio': MultipartFile.fromBytes(audio, filename: fileName),
      }),
      options: Options(
        sendTimeout: const Duration(minutes: 5),
        receiveTimeout: const Duration(minutes: 6),
      ),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<void> studyDeleteNote(int id) async {
    await _dio.delete<Map<String, dynamic>>('/api/v1/study/notes/$id');
  }

  /// «مساعد المحل»: the shop's info, products, Q&A and the auto-reply switch.
  Future<Map<String, dynamic>> shopProfile() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/shop');
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> shopSave(Map<String, dynamic> fields) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/shop',
      data: fields,
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// [kind] is `products` or `faqs`.
  Future<Map<String, dynamic>> shopAddItem(
    String kind,
    Map<String, dynamic> item,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/shop/$kind',
      data: item,
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> shopUpdateItem(
    String kind,
    int id,
    Map<String, dynamic> item,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/shop/$kind/$id',
      data: item,
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> shopDeleteItem(String kind, int id) async {
    final response = await _dio.delete<Map<String, dynamic>>(
      '/api/v1/shop/$kind/$id',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// What the assistant would answer a customer; nothing is sent.
  Future<Map<String, dynamic>> shopPreview(String message) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/shop/preview',
      data: {'message': message},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Switches the assistant on or off for one customer.
  Future<Map<String, dynamic>> shopSetBot(
    String channel,
    String customer,
    bool on,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/shop/contacts/$channel/$customer/bot',
      data: {'on': on},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// An approved template, for customers outside the free window. Paid from
  /// the shop's ChatFlex units.
  Future<Map<String, dynamic>> whatsappSendTemplate(
    String customer,
    String template,
    List<String> params,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/whatsapp/conversations/$customer/template',
      data: {'template': template, 'params': params},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// The server's Arabic explanation from a refused request, if it sent one.
  static String? errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map && data['message'] is String) {
        return data['message'] as String;
      }
    }
    return null;
  }

  /// The person tapped «تأكيد» on an offer: only now is the order placed.
  Future<Map<String, dynamic>> confirmQuote(int quote) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/links/quotes/$quote/confirm',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «وين وصل طلبي؟»: the order's status from the linked app.
  Future<Map<String, dynamic>> orderStatus(int quote) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/links/quotes/$quote/order',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «إلغاء الطلب»: asks the linked app to cancel, while it still allows it.
  Future<Map<String, dynamic>> cancelOrder(int quote) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/links/quotes/$quote/cancel',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Natural (server) voice settings, or null when the phone's own voice
  /// should be used.
  Future<NaturalVoiceConfig?> naturalVoice() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/voice/config',
    );
    final data = response.data?['data'];
    if (data is! Map) return null;
    final greeting = data['greeting'];
    final allowance = data['allowance'];
    final limited = allowance is Map && allowance['limited'] == true;
    final secondsLeft = allowance is Map && allowance['seconds_left'] is int
        ? allowance['seconds_left'] as int
        : null;
    // Older servers do not send `blocked`: then no time left means blocked.
    final blocked = allowance is Map && allowance['blocked'] is bool
        ? allowance['blocked'] as bool
        : limited && secondsLeft == 0;
    final reduced = allowance is Map && allowance['reduced'] == true;
    if (data['available'] != true || data['consent_version'] != 1) {
      return NaturalVoiceConfig(
        available: false,
        greeting: greeting is String ? greeting : null,
        voiceLimited: limited,
        voiceSecondsLeft: secondsLeft,
        voiceBlocked: blocked,
        voiceReduced: reduced,
      );
    }
    return NaturalVoiceConfig(
      available: true,
      greeting: greeting is String ? greeting : null,
      voice: data['voice'] is String ? data['voice'] as String : null,
      voiceLimited: limited,
      voiceSecondsLeft: secondsLeft,
      voiceBlocked: blocked,
      voiceReduced: reduced,
    );
  }

  /// The photo the customer sent with one of their messages.
  Future<Uint8List> messageImage(int conversationId, int messageId) async {
    final response = await _dio.get<List<int>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/image',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data!);
  }

  /// Rate one assistant reply: 'up', 'down', or 'none' to clear it.
  Future<void> rateMessage(
    int conversationId,
    int messageId,
    String rating, {
    String? comment,
  }) async {
    await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/feedback',
      data: {'rating': rating, 'comment': ?comment},
    );
  }

  /// «بلّغ» under a reply (App Store 1.2): sends the reply to the owner's review.
  /// [reason] is one of sexual, violence, hate, harassment, self_harm, illegal,
  /// spam, other. Returns the server's thank-you line.
  Future<String> reportMessage(
    int conversationId,
    int messageId,
    String reason, {
    String? note,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/report',
      data: {'reason': reason, 'note': ?note},
    );
    return (response.data?['message'] as String?) ?? '';
  }

  /// «بلّغ» on another student (leaderboard or challenge), blocked at once
  /// when [block] is true. [player] is the row's opaque `player` token.
  Future<String> reportPlayer(
    String player,
    String reason, {
    String? note,
    bool block = false,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/study/report',
      data: {'player': player, 'reason': reason, 'note': ?note, 'block': block},
    );
    return (response.data?['message'] as String?) ?? '';
  }

  /// «احظر»: the student disappears from this account's board and challenges.
  Future<String> blockPlayer(String player) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/blocks',
      data: {'player': player},
    );
    return (response.data?['message'] as String?) ?? '';
  }

  /// Students this account blocked: `id`, `nickname`, `blocked_at`.
  Future<List<Map<String, dynamic>>> blockedPlayers() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/blocks');
    return ((response.data?['data'] as List?) ?? const [])
        .whereType<Map<String, dynamic>>()
        .toList();
  }

  Future<void> unblockPlayer(int id) async {
    await _dio.delete<Map<String, dynamic>>('/api/v1/blocks/$id');
  }

  /// «اصنع لي صورة»: draws the picture a reply promised; returns the reply's
  /// new content with the picture (or a short note when it could not draw).
  Future<String> drawImage(int conversationId, int messageId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/draw',
      options: Options(receiveTimeout: const Duration(seconds: 150)),
    );
    final data = response.data?['data'];
    final content = data is Map<String, dynamic> ? data['content'] : null;
    if (content is! String) throw StateError('No content');
    return content;
  }

  /// A button under a drawn picture: `hd` (sharper, twice as big), `bg`
  /// (cut out on white) or `more` (four new options). Returns the new turn:
  /// `user` and `assistant`, each with `id` and `content`; the assistant's
  /// content is still drawing, so [drawImage] finishes it.
  Future<Map<String, dynamic>> improvePicture(
    int conversationId,
    int messageId,
    String picture,
    String action,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/pictures/'
      '${Uri.encodeComponent(picture)}/$action',
    );
    final data = response.data?['data'];
    if (data is! Map<String, dynamic>) throw StateError('No turn');
    return data;
  }

  /// «اصنع لي كروت» (owner only): the plans cards can be made for.
  Future<Map<String, dynamic>> ownerCardOptions() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/owner/cards/options',
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// Makes real subscription cards (owner only). `format` is pdf, xlsx,
  /// gift (a designed PDF) or image (the app draws the gift picture). The
  /// result holds `codes`, `plan` and, except for image, `file.url`.
  Future<Map<String, dynamic>> makeOwnerCards({
    required int planId,
    required int count,
    required String format,
    String? to,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/owner/cards',
      data: {
        'plan_id': planId,
        'count': count,
        'format': format,
        if (to != null && to.trim().isNotEmpty) 'to': to.trim(),
      },
      options: Options(receiveTimeout: const Duration(seconds: 90)),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  /// «ألبومي»: every picture the octopus showed or drew, newest first.
  Future<List<Map<String, dynamic>>> album() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/album');
    final data = response.data?['data'];
    return data is List ? data.whereType<Map<String, dynamic>>().toList() : [];
  }

  /// This week's snake board; with [score], saves it first (best one counts).
  Future<Map<String, dynamic>> snakeBoard({int? score}) async {
    final response = score == null
        ? await _dio.get<Map<String, dynamic>>('/api/v1/games/snake')
        : await _dio.post<Map<String, dynamic>>(
            '/api/v1/games/snake',
            data: {'score': score},
          );
    final data = response.data?['data'];
    return data is Map<String, dynamic> ? data : const {};
  }

  /// The saved reply read aloud. With [after], only what comes after that
  /// opening sentence (already played); empty when nothing is left.
  Future<Uint8List> speech(
    int conversationId,
    int messageId, {
    String? after,
  }) async {
    if (!secureAuthenticationTransport) throw StateError('HTTPS required');
    final response = await _dio.post<List<int>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/speech',
      data: {'consent_version': 1, 'after': ?after},
      options: Options(responseType: ResponseType.bytes),
    );
    if (after != null && response.statusCode == 204) return Uint8List(0);
    return _wav(response);
  }

  /// The opening sentence of a voice reply that is still being written, so
  /// the voice starts talking right away.
  Future<Uint8List> speechPreview(int conversationId, String text) async {
    if (!secureAuthenticationTransport) throw StateError('HTTPS required');
    final response = await _dio.post<List<int>>(
      '/api/v1/conversations/$conversationId/speech/preview',
      data: {'consent_version': 1, 'text': text},
      options: Options(responseType: ResponseType.bytes),
    );
    if (response.statusCode == 204) return Uint8List(0);
    return _wav(response);
  }

  /// One part of a kids' story read in the storyteller voice, and how many
  /// parts the whole story has.
  Future<({Uint8List audio, int parts})> storySpeech(
    int conversationId,
    int messageId,
    int part,
  ) async {
    if (!secureAuthenticationTransport) throw StateError('HTTPS required');
    final response = await _dio.post<List<int>>(
      '/api/v1/conversations/$conversationId/messages/$messageId/story/$part',
      data: {'consent_version': 1},
      options: Options(responseType: ResponseType.bytes),
    );
    final parts = int.tryParse(
      response.headers.value('x-chatflex-story-parts') ?? '',
    );
    return (audio: _wav(response), parts: parts ?? 1);
  }

  Future<Uint8List> greetingSpeech() async {
    if (!secureAuthenticationTransport) throw StateError('HTTPS required');
    final response = await _dio.get<List<int>>(
      '/api/v1/voice/greeting',
      options: Options(responseType: ResponseType.bytes),
    );
    return _wav(response);
  }

  Uint8List _wav(Response<List<int>> response) {
    final bytes = Uint8List.fromList(response.data ?? []);
    if (response.headers.value('content-type')?.split(';').first !=
            'audio/wav' ||
        bytes.length < 44 ||
        bytes.length > 8388608 ||
        String.fromCharCodes(bytes.take(4)) != 'RIFF' ||
        String.fromCharCodes(bytes.skip(8).take(4)) != 'WAVE') {
      throw StateError('Invalid speech response');
    }
    return bytes;
  }

  Future<HealthStatus> health() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/health');
    return HealthStatus.fromJson(response.data!);
  }

  Future<Map<String, dynamic>> updatePolicy(String platform) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/app/update-policy',
      queryParameters: {'platform': platform},
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<List<ModelSummary>> modelCatalog() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/models');
    final items = response.data!['data'] as List<dynamic>;
    return items
        .map((item) => ModelSummary.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<int> quoteInvoice({
    required Uint8List image,
    required String filename,
    required String prompt,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/demo/quotes',
      data: FormData.fromMap({
        'image': MultipartFile.fromBytes(image, filename: filename),
        'prompt': prompt,
      }),
    );
    return (response.data!['data'] as Map<String, dynamic>)['units'] as int;
  }

  Future<Map<String, dynamic>> executeDemoInvoice({
    required Uint8List image,
    required String filename,
    required String prompt,
    required String requestKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/demo/invoices',
      data: FormData.fromMap({
        'image': MultipartFile.fromBytes(image, filename: filename),
        'prompt': prompt,
        'request_key': requestKey,
      }),
    );
    return response.data!['data'] as Map<String, dynamic>;
  }

  Future<List<Map<String, dynamic>>> demoInvoices() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/demo/invoices',
    );
    return (response.data!['data'] as List<dynamic>)
        .cast<Map<String, dynamic>>();
  }
}

class NaturalVoiceConfig {
  const NaturalVoiceConfig({
    required this.available,
    this.greeting,
    this.voice,
    this.voiceLimited = false,
    this.voiceSecondsLeft,
    this.voiceBlocked = false,
    this.voiceReduced = false,
  });
  final bool available;
  final String? greeting;
  final String? voice;

  /// A free account whose voice conversation time is limited each day.
  final bool voiceLimited;

  /// Seconds of voice conversation left today, or null when unlimited.
  final int? voiceSecondsLeft;

  /// No free minutes left and no plan: the voice conversation is closed.
  final bool voiceBlocked;

  /// The plan's voice minutes ran out: still talking, on the phone's voice.
  final bool voiceReduced;

  bool get voiceTimeUsedUp => voiceBlocked;
}

/// Why the server refused a Google or Apple sign-in, such as
/// `email_required`, `provider_not_configured` or `invalid_social_token`.
class SocialSignInFailure implements Exception {
  const SocialSignInFailure(this.code);
  final String code;

  @override
  String toString() => 'SocialSignInFailure($code)';
}
