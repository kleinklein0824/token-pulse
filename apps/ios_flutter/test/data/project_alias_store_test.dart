import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/data/cache/snapshot_cache.dart';
import 'package:token_pulse/data/storage/project_alias_store.dart';

import '../helpers/pump.dart';

final String hashA = 'a3f9c1${'0' * 58}';
final String hashB = 'b7d2e4${'0' * 58}';

void main() {
  group('ProjectAliasStore', () {
    test('persists trimmed aliases in SharedPreferences under the dedicated local key', () async {
      final prefs = await mockPrefs();
      final store = ProjectAliasStore(prefs);
      expect(store.readAll(), isEmpty);
      expect(store.aliasFor(hashA), isNull);

      await store.setAlias(hashA, '  个人博客重构  ');
      expect(store.readAll(), <String, String>{hashA: '个人博客重构'});
      expect(store.aliasFor(hashA), '个人博客重构');
      expect(prefs.getString(AppConstants.uiProjectAliasesKey), contains('个人博客重构'));
      expect(AppConstants.uiProjectAliasesKey.startsWith(AppConstants.cacheKeyPrefix), isFalse);

      await store.setAlias(hashB, '内部实验');
      expect(store.readAll(), <String, String>{hashA: '个人博客重构', hashB: '内部实验'});
    });

    test('blank alias or removeAlias deletes the entry and the key when empty', () async {
      final prefs = await mockPrefs();
      final store = ProjectAliasStore(prefs);
      await store.setAlias(hashA, 'A');
      await store.setAlias(hashB, 'B');

      await store.setAlias(hashA, '   ');
      expect(store.readAll(), <String, String>{hashB: 'B'});

      await store.removeAlias(hashB);
      expect(store.readAll(), isEmpty);
      expect(prefs.getString(AppConstants.uiProjectAliasesKey), isNull);
    });

    test('corrupt or non-string entries are ignored without throwing', () async {
      final corrupt = await mockPrefs(<String, Object>{AppConstants.uiProjectAliasesKey: 'not-json'});
      expect(ProjectAliasStore(corrupt).readAll(), isEmpty);

      final list = await mockPrefs(<String, Object>{AppConstants.uiProjectAliasesKey: '["a"]'});
      expect(ProjectAliasStore(list).readAll(), isEmpty);

      final mixed = await mockPrefs(<String, Object>{
        AppConstants.uiProjectAliasesKey: '{"a":1,"b":" ok ","c":"   ","":"empty key"}',
      });
      expect(ProjectAliasStore(mixed).readAll(), <String, String>{'b': 'ok'});
    });

    test('clearing cached snapshots keeps local aliases intact', () async {
      final prefs = await mockPrefs();
      final store = ProjectAliasStore(prefs);
      final cache = SnapshotCache(prefs);
      await store.setAlias(hashA, '个人博客重构');
      await cache.write(CacheKeys.projects('today'), <String, dynamic>{'projects': <Object>[]});
      expect(cache.entryCount, 1);

      final removed = await cache.clear();
      expect(removed, 1);
      expect(cache.entryCount, 0);
      expect(store.aliasFor(hashA), '个人博客重构');
    });
  });
}