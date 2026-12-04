import 'dart:typed_data';

import 'package:api_client/api_client.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('speech requests carry the user session and consent for the exact saved reply', () async {
    final bytes = Uint8List(44)
      ..setAll(0, 'RIFF'.codeUnits)
      ..setAll(8, 'WAVE'.codeUnits);
    final requests = <RequestOptions>[];
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests.add(options);
            handler.resolve(
              Response<List<int>>(
                requestOptions: options,
                data: bytes,
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-type': ['audio/wav'],
                }),
              ),
            );
          },
        ),
      );
    final api = ChatFlexApiClient(baseUrl: 'https://example.test', dio: dio)
      ..setToken('app-session');
    expect(await api.speech(4, 9), bytes);
    expect(requests.single.path, '/api/v1/conversations/4/messages/9/speech');
    expect(requests.single.data, {'consent_version': 1});
    expect(requests.single.headers['Authorization'], 'Bearer app-session');
  });

  test('invalid audio and insecure transport cannot reach playback', () async {
    var calls = 0;
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            calls++;
            handler.resolve(
              Response<List<int>>(
                requestOptions: options,
                data: [1, 2, 3],
                statusCode: 200,
                headers: Headers.fromMap({
                  'content-type': ['application/json'],
                }),
              ),
            );
          },
        ),
      );
    final api = ChatFlexApiClient(baseUrl: 'https://example.test', dio: dio);
    await expectLater(api.speech(4, 9), throwsStateError);
    expect(calls, 1);
    dio.options.baseUrl = 'http://untrusted.example';
    await expectLater(api.speech(4, 9), throwsStateError);
    expect(calls, 1);
  });
}
