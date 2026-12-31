import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

import 'io_errors.dart';

/// High-level failure category used by the UI and the cache fallback policy.
enum ApiErrorKind { network, timeout, http, parse, configuration, cancelled, unknown }

/// Unified exception for every API failure (transport, HTTP envelope, config).
class ApiException implements Exception {
  const ApiException({
    required this.code,
    required this.message,
    this.statusCode,
    this.kind = ApiErrorKind.unknown,
    this.details,
  });

  /// Machine readable code: server `error.code`, or one of the local codes
  /// (`timeout`, `network_error`, `parse_error`, `not_configured`, ...).
  final String code;
  final String message;
  final int? statusCode;
  final ApiErrorKind kind;
  final Object? details;

  bool get isNetworkError => kind == ApiErrorKind.network || kind == ApiErrorKind.timeout;
  bool get isUnauthorized => statusCode == 401 || code == 'unauthorized';
  bool get isConflict => statusCode == 409 || code == 'conflict';

  /// Whether a cached snapshot may be shown instead of the error.
  /// Auth / validation / conflict errors always surface to the user.
  bool get isFallbackEligible {
    if (kind == ApiErrorKind.network || kind == ApiErrorKind.timeout) return true;
    return kind == ApiErrorKind.http && (statusCode ?? 0) >= 500;
  }

  /// Chinese message shown in banners, snack bars and error views.
  String get userMessage {
    switch (kind) {
      case ApiErrorKind.timeout:
        return '请求超时（15 秒），请检查网络或服务器地址';
      case ApiErrorKind.network:
        if (kIsWeb) {
          return '无法连接服务器：请确认云端可访问，且当前页面来源已被服务端 CORS 放行（本地开发请用 http://localhost:5273 启动）';
        }
        return '无法连接服务器，请检查网络或服务器地址';
      case ApiErrorKind.configuration:
        return message;
      case ApiErrorKind.cancelled:
        return '请求已取消';
      case ApiErrorKind.parse:
        return '服务器返回数据格式异常';
      case ApiErrorKind.http:
        if (statusCode == 401 || code == 'unauthorized') {
          return 'Read Token 无效或已失效，请在设置中重新配置';
        }
        if (statusCode == 403 || code == 'forbidden') {
          return '当前 Token 没有访问该资源的权限';
        }
        if (statusCode == 409 || code == 'conflict') {
          return '配置版本冲突，请刷新后重试';
        }
        if (statusCode == 422 || code == 'validation_error') {
          return '请求参数校验失败：$message';
        }
        if (statusCode == 429 || code == 'rate_limited') {
          return '请求过于频繁，请稍后重试';
        }
        return message.isNotEmpty ? message : '服务器错误（${statusCode ?? '未知'}）';
      case ApiErrorKind.unknown:
        return message.isNotEmpty ? message : '发生未知错误';
    }
  }

  /// Map a [DioException] to the unified exception. Server error envelopes
  /// (`{ "error": { "code", "message", "details" } }`) are decoded when present.
  factory ApiException.fromDio(DioException error) {
    final inner = error.error;
    if (inner is ApiException) return inner;
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return const ApiException(code: 'timeout', message: 'Request timed out', kind: ApiErrorKind.timeout);
      case DioExceptionType.connectionError:
        return const ApiException(code: 'network_error', message: 'Connection failed', kind: ApiErrorKind.network);
      case DioExceptionType.badCertificate:
        return const ApiException(code: 'bad_certificate', message: 'TLS certificate rejected', kind: ApiErrorKind.network);
      case DioExceptionType.cancel:
        return const ApiException(code: 'cancelled', message: 'Request cancelled', kind: ApiErrorKind.cancelled);
      case DioExceptionType.badResponse:
        return _fromResponse(error.response);
      case DioExceptionType.unknown:
        if (isNetworkIoError(inner)) {
          return const ApiException(code: 'network_error', message: 'Connection failed', kind: ApiErrorKind.network);
        }
        if (inner is TimeoutException) {
          return const ApiException(code: 'timeout', message: 'Request timed out', kind: ApiErrorKind.timeout);
        }
        if (inner is FormatException) {
          return const ApiException(code: 'parse_error', message: 'Invalid response payload', kind: ApiErrorKind.parse);
        }
        return ApiException(code: 'unknown_error', message: error.message ?? 'Unknown network error');
    }
  }

  static ApiException _fromResponse(Response<dynamic>? response) {
    final status = response?.statusCode ?? 0;
    var code = _defaultCodeForStatus(status);
    var message = '';
    Object? details;
    var data = response?.data;
    if (data is String && data.isNotEmpty) {
      try {
        data = jsonDecode(data);
      } catch (_) {
        // Non-JSON error body: fall back to the HTTP status code.
      }
    }
    if (data is Map) {
      final err = data['error'];
      if (err is Map) {
        final c = err['code'];
        final m = err['message'];
        if (c is String && c.isNotEmpty) code = c;
        if (m is String) message = m;
        details = err['details'];
      }
    }
    if (message.isEmpty) message = 'HTTP $status';
    return ApiException(code: code, message: message, statusCode: status, kind: ApiErrorKind.http, details: details);
  }

  static String _defaultCodeForStatus(int status) {
    switch (status) {
      case 400:
        return 'invalid_request';
      case 401:
        return 'unauthorized';
      case 403:
        return 'forbidden';
      case 404:
        return 'not_found';
      case 405:
        return 'method_not_allowed';
      case 409:
        return 'conflict';
      case 413:
        return 'payload_too_large';
      case 422:
        return 'validation_error';
      case 429:
        return 'rate_limited';
      case 500:
        return 'internal_error';
      default:
        return status >= 500 ? 'internal_error' : 'http_error';
    }
  }

  @override
  String toString() => 'ApiException(code: $code, statusCode: $statusCode, kind: $kind, message: $message)';
}
