import 'package:flutter/foundation.dart' show kIsWeb;

import '../core/errors/api_exception.dart';
import '../core/network/api_client.dart';
import '../core/storage/config_store.dart';

/// Credentials discovered from a running `token-pulse local` instance.
class LocalPairing {
  const LocalPairing({required this.serverUrl, required this.readToken, this.deviceName});

  /// Already normalized API base (ends with `/api/v1`).
  final String serverUrl;
  final String readToken;
  final String? deviceName;
}

/// Finds the local TokenPulse engine and fetches a Read Token automatically.
///
/// * Web build hosted by the local engine: same origin is tried first, so the
///   whole dashboard works without CORS or manual URL entry.
/// * Desktop / mobile: loopback candidates (`127.0.0.1`, then `localhost`).
///   An explicit `--dart-define=TOKEN_PULSE_LOCAL_URL=...` overrides the
///   default port and is tried first.
class LocalDiscovery {
  LocalDiscovery({ApiClient? client, List<String>? candidates})
      : _client = client ?? ApiClient(),
        _explicitCandidates = candidates;

  static const String defaultLocalUrl = 'http://127.0.0.1:8787';
  static const String _envUrl = String.fromEnvironment('TOKEN_PULSE_LOCAL_URL');

  final ApiClient _client;
  final List<String>? _explicitCandidates;

  /// Candidate roots (scheme + host + port, without `/api/v1`), in try order.
  List<String> get candidates {
    final explicit = _explicitCandidates;
    if (explicit != null) return explicit.map(_trimSlash).where((value) => value.isNotEmpty).toList();
    final list = <String>[];
    if (_envUrl.trim().isNotEmpty) list.add(_trimSlash(_envUrl.trim()));
    if (kIsWeb) {
      final origin = Uri.base.origin;
      if (origin.startsWith('http://') || origin.startsWith('https://')) list.add(_trimSlash(origin));
    }
    list.add(defaultLocalUrl);
    list.add('http://localhost:8787');
    final seen = <String>{};
    return list.where(seen.add).toList();
  }

  /// Probes every candidate and returns the first valid pairing.
  ///
  /// Throws [ApiException] with code `local_unavailable` when no local engine
  /// answers (for example because `token-pulse local` is not running).
  Future<LocalPairing> discover() async {
    for (final candidate in candidates) {
      try {
        final json = await _client.getJson(baseUrl: candidate, token: '', path: '/api/v1/local/pair');
        if (json['ok'] != true) continue;
        final readToken = (json['read_token'] as String? ?? '').trim();
        if (readToken.isEmpty) continue;
        final reported = (json['server_url'] as String? ?? '').trim();
        // On web, keep API calls same-origin when the dashboard itself is
        // hosted by the local engine (e.g. opened via http://localhost:8787).
        final base = kIsWeb && candidate == _trimSlash(Uri.base.origin)
            ? candidate
            : (reported.isNotEmpty ? reported : candidate);
        final deviceName = json['device_name'];
        return LocalPairing(
          serverUrl: normalizeBaseUrl(base),
          readToken: readToken,
          deviceName: deviceName is String && deviceName.isNotEmpty ? deviceName : null,
        );
      } on ApiException {
        // Candidate unreachable or rejected: try the next one.
        continue;
      } catch (_) {
        continue;
      }
    }
    throw const ApiException(
      code: 'local_unavailable',
      message: '未发现本机服务：请先在电脑上运行 token-pulse local（默认 http://127.0.0.1:8787），再点击“自动发现本机服务”',
      kind: ApiErrorKind.configuration,
    );
  }

  static String _trimSlash(String value) {
    var url = value.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }
}
