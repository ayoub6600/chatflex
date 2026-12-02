import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_models/shared_models.dart';

void main() {
  test('only a confirmed recovery status is treated as success', () async {
    var status = 'unrelated_status';
    final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.path, '/api/v1/auth/forgot-password');
            expect(options.data, {
              'email': 'owner@example.test',
              'locale': 'en',
            });
            handler.resolve(
              Response(
                requestOptions: options,
                statusCode: 202,
                data: {
                  'data': {'status': status},
                },
              ),
            );
          },
        ),
      );
    final api = ChatFlexApiClient(
      baseUrl: 'https://api.example.test',
      dio: dio,
    );
    expect(
      await api.forgotPassword('owner@example.test', 'en'),
      AccountActionIssue.network,
    );
    status = 'recovery_requested';
    expect(await api.forgotPassword('owner@example.test', 'en'), isNull);
  });

  for (final (status, issue) in [
    (503, AccountActionIssue.unavailable),
    (429, AccountActionIssue.rateLimited),
    (401, AccountActionIssue.signedOut),
    (403, AccountActionIssue.invalidLink),
    (422, AccountActionIssue.invalidInput),
  ]) {
    test('recovery maps HTTP $status to a safe application error', () async {
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              handler.reject(
                DioException(
                  requestOptions: options,
                  type: DioExceptionType.badResponse,
                  response: Response(
                    requestOptions: options,
                    statusCode: status,
                    data: {},
                  ),
                ),
              );
            },
          ),
        );
      final api = ChatFlexApiClient(
        baseUrl: 'https://api.example.test',
        dio: dio,
      );
      expect(await api.forgotPassword('owner@example.test', 'ar'), issue);
    });
  }

  test(
    'verification cannot post proof to an email-provided destination',
    () async {
      var calls = 0;
      final dio = Dio(BaseOptions(baseUrl: 'https://api.example.test'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              calls++;
              expect(options.uri.host, 'api.example.test');
              expect(options.path, '/api/v1/auth/email/verify/7/${'a' * 40}');
              expect(options.queryParameters, {
                'expires': '123456',
                'signature': 'b' * 64,
              });
              handler.resolve(
                Response(
                  requestOptions: options,
                  statusCode: 200,
                  data: {
                    'data': {'status': 'email_verified'},
                  },
                ),
              );
            },
          ),
        );
      final api = ChatFlexApiClient(
        baseUrl: 'https://api.example.test',
        dio: dio,
      );
      expect(
        await api.verifyEmail({'id': '../admin'}),
        AccountActionIssue.invalidLink,
      );
      expect(calls, 0);
      expect(
        await api.verifyEmail({
          'id': '7',
          'hash': 'a' * 40,
          'expires': '123456',
          'signature': 'b' * 64,
          'url': 'https://evil.example',
        }),
        isNull,
      );
      expect(calls, 1);
    },
  );
}
