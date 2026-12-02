library;

import 'package:dio/dio.dart';
import 'package:shared_models/shared_models.dart';

class ChatFlexApiClient {
  ChatFlexApiClient({required String baseUrl, Dio? dio})
    : _dio = dio ?? Dio(BaseOptions(baseUrl: baseUrl));

  final Dio _dio;

  Future<HealthStatus> health() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/health');
    return HealthStatus.fromJson(response.data!);
  }

  Future<List<ModelSummary>> modelCatalog() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/models');
    final items = response.data!['data'] as List<dynamic>;
    return items
        .map((item) => ModelSummary.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }
}
