import 'package:dio/dio.dart';

/// Result returned by the loopback launcher helper (`scripts/local-launcher.mjs`).
class LocalLauncherResult {
  const LocalLauncherResult({
    required this.ok,
    this.alreadyRunning = false,
    this.port,
    this.serverUrl,
    this.message,
  });

  final bool ok;
  final bool alreadyRunning;
  final int? port;
  final String? serverUrl;
  final String? message;
}

/// Raised when the launcher helper is unreachable or times out.
class LocalLauncherException implements Exception {
  const LocalLauncherException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// HTTP client for the TokenPulse local launcher helper.
///
/// The helper listens on 127.0.0.1:8790 and can install dependencies, build
/// the workspace and spawn `token-pulse local` on demand.
class LocalLauncherClient {
  LocalLauncherClient({
    Dio? dio,
    this.baseUrl = defaultBaseUrl,
    this.timeout = const Duration(seconds: 180),
  }) : _dio = dio ?? Dio();

  static const String defaultBaseUrl = 'http://127.0.0.1:8790';

  final Dio _dio;
  final String baseUrl;
  final Duration timeout;

  Future<LocalLauncherResult> launch() async {
    try {
      final response = await _dio.post<dynamic>(
        '$baseUrl/launch',
        data: const <String, dynamic>{},
        options: Options(
          headers: const <String, String>{
            'Content-Type': 'application/json',
            'X-TokenPulse-Launch': '1',
          },
          sendTimeout: const Duration(seconds: 10),
          receiveTimeout: timeout,
          validateStatus: (_) => true,
        ),
      );
      final raw = response.data;
      final data = raw is Map ? raw : const <String, dynamic>{};
      if (response.statusCode == 200 && data['ok'] == true) {
        final rawPort = data['port'];
        return LocalLauncherResult(
          ok: true,
          alreadyRunning: data['already_running'] == true,
          port: rawPort is int ? rawPort : int.tryParse('$rawPort'),
          serverUrl: data['server_url'] is String
              ? data['server_url'] as String
              : null,
        );
      }
      final message =
          (data['message'] is String ? data['message'] as String : null) ??
          (data['error'] is String ? data['error'] as String : null) ??
          '本机启动助手返回 HTTP ${response.statusCode}';
      return LocalLauncherResult(ok: false, message: message);
    } on DioException catch (error) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        throw const LocalLauncherException(
          '启动本机服务超时：请查看本机启动助手窗口，或在终端运行 pnpm run local 查看详情',
        );
      }
      throw const LocalLauncherException(
        '未检测到本机启动助手：请在 VS Code 中打开本项目并允许自动任务，或运行 pnpm run local:helper / pnpm run dev:web 后重试',
      );
    } catch (error) {
      throw LocalLauncherException('调用本机启动助手失败：$error');
    }
  }
}
