import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/providers/data_providers.dart';
import 'package:token_pulse/services/widget_bridge.dart';

import '../helpers/fixtures.dart';

void main() {
  group('WidgetSnapshot', () {
    test('toWidgetData uses flat snake_case keys', () {
      final snapshot = WidgetSnapshot(
        todayTokens: 128000,
        todayCostUsd: 1.23,
        todayCacheHitRate: 0.64,
        topHarnessName: 'claude-code',
        topHarnessId: 'claude-code',
        topHarnessTokens: 76800,
        topModelName: 'claude-sonnet-4',
        topModelTokens: 74000,
        updatedAt: DateTime.utc(2026, 3, 15, 2),
      );
      final data = snapshot.toWidgetData();
      expect(data.keys.toSet(), AppConstants.widgetKeys.toSet());
      for (final key in data.keys) {
        expect(RegExp(r'^[a-z0-9_]+$').hasMatch(key), isTrue, reason: key);
      }
      expect(data['tp_today_tokens'], 128000);
      expect(data['tp_today_cost_usd'], 1.23);
      expect(data['tp_today_cache_hit_rate'], 0.64);
      expect(data['tp_top_harness'], 'claude-code');
      expect(data['tp_top_harness_id'], 'claude-code');
      expect(data['tp_top_harness_tokens'], 76800);
      expect(data['tp_top_model'], 'claude-sonnet-4');
      expect(data['tp_top_model_tokens'], 74000);
      expect(data['tp_updated_at'], '2026-03-15T02:00:00.000Z');
    });

    test('null optional fields degrade to em dash / zero and omit the hit rate', () {
      final data = WidgetSnapshot(todayTokens: 0, todayCostUsd: 0, updatedAt: DateTime.utc(2026, 3, 15)).toWidgetData();
      expect(data.containsKey('tp_today_cache_hit_rate'), isFalse);
      expect(data['tp_top_harness'], '—');
      expect(data['tp_top_harness_id'], '');
      expect(data['tp_top_harness_tokens'], 0);
      expect(data['tp_top_model'], '—');
      expect(data['tp_top_model_tokens'], 0);
    });
  });

  group('buildWidgetSnapshot', () {
    test('picks the highest-token harness and canonical model', () {
      final summary = results.summary(totalTokens: 128000, estimatedCostUsd: 1.23);
      final overview = results.overview();
      final models = <ModelAggregate>[
        const ModelAggregate(canonicalModel: 'gpt-5.2', totalTokens: 14400),
        const ModelAggregate(canonicalModel: 'claude-sonnet-4', totalTokens: 74000),
        const ModelAggregate(canonicalModel: 'gemini-2.5-pro', totalTokens: 12800),
      ];
      final snapshot = buildWidgetSnapshot(
        summary: summary,
        harnesses: overview.harnesses,
        models: models,
        fetchedAt: DateTime.utc(2026, 3, 15, 2, 30),
      );
      expect(snapshot.todayTokens, 128000);
      expect(snapshot.todayCostUsd, 1.23);
      expect(snapshot.todayCacheHitRate, 0.64);
      expect(snapshot.topHarnessId, 'claude-code');
      expect(snapshot.topHarnessName, 'Claude Code');
      expect(snapshot.topHarnessTokens, 76800);
      expect(snapshot.topModelName, 'claude-sonnet-4');
      expect(snapshot.topModelTokens, 74000);
      expect(snapshot.updatedAt, DateTime.utc(2026, 3, 15, 2, 30));
      expect(snapshot.toWidgetData()['tp_updated_at'], '2026-03-15T02:30:00.000Z');
    });

    test('empty lists leave top entries null', () {
      final snapshot = buildWidgetSnapshot(
        summary: results.summary(),
        harnesses: const [],
        models: const [],
        fetchedAt: DateTime.utc(2026, 3, 15),
      );
      expect(snapshot.topHarnessId, isNull);
      expect(snapshot.topModelName, isNull);
    });
  });

  test('HomeWidgetBridge.sync never throws when the platform plugin is missing', () async {
    final bridge = HomeWidgetBridge();
    final snapshot = WidgetSnapshot(
      todayTokens: 10,
      todayCostUsd: 0.01,
      topHarnessName: 'codex',
      topHarnessId: 'codex',
      topHarnessTokens: 10,
      topModelName: 'gpt-5.2',
      topModelTokens: 10,
      updatedAt: DateTime.utc(2026, 3, 15),
    );
    await expectLater(bridge.sync(snapshot), completes);
  });
}
