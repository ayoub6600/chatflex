library;

import 'dart:typed_data';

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
