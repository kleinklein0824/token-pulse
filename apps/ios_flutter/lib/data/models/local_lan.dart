/// Local-mode pairing + LAN state returned by `/api/v1/local/pair` and
/// `/api/v1/local/lan` (loopback-only endpoints).
class LocalLanInfo {
  const LocalLanInfo({
    required this.serverUrl,
    required this.readToken,
    this.deviceName,
    this.lanEnabled = false,
    this.lanUrls = const <String>[],
  });

  factory LocalLanInfo.fromJson(Map<String, dynamic> json) {
    final rawUrls = json['lan_urls'];
    return LocalLanInfo(
      serverUrl: (json['server_url'] as String? ?? '').trim(),
      readToken: (json['read_token'] as String? ?? '').trim(),
      deviceName: json['device_name'] as String?,
      lanEnabled: json['lan_enabled'] == true,
      lanUrls: rawUrls is List
          ? rawUrls.whereType<String>().map((String value) => value.trim()).where((String value) => value.isNotEmpty).toList(growable: false)
          : const <String>[],
    );
  }

  final String serverUrl;
  final String readToken;
  final String? deviceName;
  final bool lanEnabled;
  final List<String> lanUrls;

  /// LAN base URL a phone should enter (already includes `/api/v1`), or null when none is known.
  String? get primaryLanBaseUrl {
    if (lanUrls.isEmpty) return null;
    return normalizeLanBaseUrl(lanUrls.first);
  }
}

/// Adds `/api/v1` to a LAN root URL such as `http://192.168.1.20:8787`.
String normalizeLanBaseUrl(String raw) {
  var url = raw.trim();
  while (url.endsWith('/')) {
    url = url.substring(0, url.length - 1);
  }
  if (url.isEmpty) return url;
  return url.endsWith('/api/v1') ? url : '$url/api/v1';
}
