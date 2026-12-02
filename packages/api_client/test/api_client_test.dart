import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dart:typed_data';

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

  test(
    'applies and clears the session token for conversation requests',
    () async {
      final seen = <String?>[];
      final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              seen.add(options.headers['Authorization'] as String?);
              handler.resolve(
                Response<Map<String, dynamic>>(
                  requestOptions: options,
                  data: {'data': <dynamic>[]},
                  statusCode: 200,
                ),
              );
            },
          ),
        );
      final client = ChatFlexApiClient(
        baseUrl: 'https://example.test',
        dio: dio,
      );
      client.setToken('device-token');
      await client.conversations();
      client.setToken(null);
      await client.conversations();
      expect(seen, ['Bearer device-token', null]);
    },
  );

  test('sends an invoice image and prompt and reads the mock quote', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.path, '/api/v1/demo/quotes');
            final form = options.data as FormData;
            expect(form.fields.single.key, 'prompt');
            expect(form.fields.single.value, 'اشرح الفاتورة');
            expect(form.files.single.key, 'image');
            handler.resolve(
              Response<Map<String, dynamic>>(
                requestOptions: options,
                data: {
                  'data': {'units': 2},
                },
                statusCode: 200,
              ),
            );
          },
        ),
      );

    final units =
        await ChatFlexApiClient(
          baseUrl: 'https://example.test',
          dio: dio,
        ).quoteInvoice(
          image: Uint8List.fromList([1, 2]),
          filename: 'invoice.png',
          prompt: 'اشرح الفاتورة',
        );

    expect(units, 2);
  });
}
