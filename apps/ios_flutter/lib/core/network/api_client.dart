import 'package:dio/dio.dart';

import '../constants/app_constants.dart';
import '../errors/api_exception.dart';

/// Thin Dio wrapper: injects baseUrl + Bearer Read Token, applies the 15s
/// timeout and maps every failure to [ApiException].
class ApiClient {
  ApiClient({Dio? dio}) : _dio = dio ?? Dio() {
    _dio.options = BaseOptions(
      connectTimeout: AppConstants.requestTimeout,
      sendTimeout: AppConstants.requestTimeout,
      receiveTimeout: AppConstants.requestTimeout,
      responseType: ResponseType.json,
      headers: const <String, dynamic>{'Accept': 'application/json'},
    );
  }

  final Dio _dio;

  Dio get dio => _dio;

  Future<Map<String, dynamic>> getJson({
    required String baseUrl,
    required String token,
    required String path,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) {
    return _send(method: 'GET', baseUrl: baseUrl, token: token, path: path, query: query, headers: headers);
  }

  Future<Map<String, dynamic>> putJson({
    required String baseUrl,
    required String token,
    required String path,
    required Map<String, dynamic> body,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) {
    return _send(method: 'PUT', baseUrl: baseUrl, token: token, path: path, query: query, headers: headers, body: body);
  }

  Future<Map<String, dynamic>> postJson({
    required String baseUrl,
    required String token,
    required String path,
    required Map<String, dynamic> body,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) {
    return _send(method: 'POST', baseUrl: baseUrl, token: token, path: path, query: query, headers: headers, body: body);
  }

  Future<Map<String, dynamic>> _send({
    required String method,
    required String baseUrl,
    required String token,
    required String path,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
    Map<String, dynamic>? body,
  }) async {
    if (baseUrl.trim().isEmpty) {
      throw const ApiException(code: 'not_configured', message: '尚未配置云端服务地址与 Read Token', kind: ApiErrorKind.configuration);
    }
    final request = RequestOptions(
      baseUrl: baseUrl,
      path: path,
      method: method,
      queryParameters: query == null ? null : _compactQuery(query),
      data: body,
      headers: <String, dynamic>{
        'Accept': 'application/json',
        // Do not send Cache-Control/Pragma here: they are not CORS-safelisted
        // request headers and would force a preflight that older servers reject.
        // The server already answers /api/v1/* with Cache-Control: no-store.
        if (token.isNotEmpty) 'Authorization': 'Bearer $token',
        ...?headers,
        if (body != null) 'Content-Type': 'application/json',
      },
      connectTimeout: AppConstants.requestTimeout,
      sendTimeout: AppConstants.requestTimeout,
      receiveTimeout: AppConstants.requestTimeout,
      responseType: ResponseType.json,
    );
    try {
      final response = await _dio.fetch<Map<String, dynamic>>(request);
      final data = response.data;
      if (data == null) {
        throw const ApiException(code: 'parse_error', message: 'Empty response body', kind: ApiErrorKind.parse);
      }
      return data;
    } on DioException catch (error) {
      throw ApiException.fromDio(error);
    } on ApiException {
      rethrow;
    } catch (error) {
      throw ApiException(code: 'parse_error', message: 'Unexpected response payload: $error', kind: ApiErrorKind.parse);
    }
  }

  static Map<String, dynamic> _compactQuery(Map<String, dynamic> query) {
    final result = <String, dynamic>{};
    query.forEach((key, value) {
      if (value == null) return;
      if (value is String && value.isEmpty) return;
      result[key] = value;
    });
    return result;
  }
}
