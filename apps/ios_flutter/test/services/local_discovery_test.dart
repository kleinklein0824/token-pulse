import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/network/api_client.dart';
import 'package:token_pulse/services/local_discovery.dart';

class _FakeApiClient extends ApiClient {
  _FakeApiClient(this.responder);

  final Map<String, dynamic> Function(String baseUrl) responder;
  final List<String> requested = <String>[];
  final List<String> tokens = <String>[];

  @override
  Future<Map<String, dynamic>> getJson({
    required String baseUrl,
    required String token,
    required String path,
    Map<String, dynamic>? query,
    Map<String, String>? headers,
  }) async {
    requested.add('$baseUrl$path');
    tokens.add(token);
    return responder(baseUrl);
  }
}

void main() {
  group('LocalDiscovery', () {
    test('tries candidates in order and returns a normalized pairing', () async {
      final client = _FakeApiClient((baseUrl) {
        if (baseUrl == 'http://127.0.0.1:9999') {
          throw const ApiException(code: 'network_error', message: 'Connection failed', kind: ApiErrorKind.network);
        }
        return <String, dynamic>{
          'ok': true,
          'mode': 'local',
          'server_url': 'http://127.0.0.1:8787',
          'read_token': 'tp_rd_local',
          'device_name': 'Workstation-Win',
        };
      });
      final discovery = LocalDiscovery(client: client, candidates: <String>['http://127.0.0.1:9999/', ' http://127.0.0.1:8787 ']);

      final pairing = await discovery.discover();

      expect(client.requested, <String>['http://127.0.0.1:9999/api/v1/local/pair', 'http://127.0.0.1:8787/api/v1/local/pair']);
      expect(client.tokens, everyElement(isEmpty));
      expect(pairing.serverUrl, 'http://127.0.0.1:8787/api/v1');
      expect(pairing.readToken, 'tp_rd_local');
      expect(pairing.deviceName, 'Workstation-Win');
    });

    test('keeps an already normalized server_url from the pair response', () async {
      final client = _FakeApiClient((_) => <String, dynamic>{
            'ok': true,
            'mode': 'local',
            'server_url': 'http://127.0.0.1:9000/api/v1',
            'read_token': 'tp_rd_other',
          });
      final discovery = LocalDiscovery(client: client, candidates: <String>['http://127.0.0.1:9000']);

      final pairing = await discovery.discover();

      expect(pairing.serverUrl, 'http://127.0.0.1:9000/api/v1');
      expect(pairing.readToken, 'tp_rd_other');
      expect(pairing.deviceName, isNull);
    });

    test('skips malformed or negative responses and reports local_unavailable when nothing answers', () async {
      final client = _FakeApiClient((baseUrl) {
        if (baseUrl == 'http://127.0.0.1:8787') {
          return <String, dynamic>{'ok': true, 'mode': 'local', 'read_token': ''};
        }
        if (baseUrl == 'http://localhost:8787') {
          return <String, dynamic>{'ok': false, 'mode': 'local', 'read_token': 'tp_rd_ignored'};
        }
        throw const ApiException(code: 'network_error', message: 'Connection failed', kind: ApiErrorKind.network);
      });
      final discovery = LocalDiscovery(client: client, candidates: <String>['http://127.0.0.1:8787', 'http://localhost:8787', 'http://127.0.0.1:8788']);

      await expectLater(
        discovery.discover(),
        throwsA(
          isA<ApiException>()
              .having((e) => e.code, 'code', 'local_unavailable')
              .having((e) => e.kind, 'kind', ApiErrorKind.configuration)
              .having((e) => e.userMessage, 'userMessage', contains('token-pulse local')),
        ),
      );
      expect(client.requested.length, 3);
    });

    test('default candidates probe the loopback local port and localhost', () {
      final candidates = LocalDiscovery(client: _FakeApiClient((_) => <String, dynamic>{})).candidates;
      expect(candidates, contains('http://127.0.0.1:8787'));
      expect(candidates, contains('http://localhost:8787'));
      expect(candidates.toSet().length, candidates.length);
      expect(candidates.every((c) => !c.endsWith('/')), isTrue);
    });
  });
}
