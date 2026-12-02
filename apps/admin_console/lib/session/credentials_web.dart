import 'package:dio/dio.dart';
import 'package:dio/browser.dart';

void enableCookies(Dio dio) {
  dio.httpClientAdapter = BrowserHttpClientAdapter(withCredentials: true);
}
