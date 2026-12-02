import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the typed health endpoint', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response<Map<String, dynamic>>(
              requestOptions: options,
              data: {'status': 'ok', 'version': 'v1'},
              statusCode: 200,
            ),
          ),
        ),
      );

    final status = await ChatFlexApiClient(
      baseUrl: 'https://example.test',
      dio: dio,
    ).health();

    expect(status.status, 'ok');
    expect(status.version, 'v1');
  });
}
