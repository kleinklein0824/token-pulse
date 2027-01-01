import 'dart:async';

import 'package:fl_chart/fl_chart.dart' hide GaugeRing;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/overview/overview_page.dart';
import 'package:token_pulse/widgets/gauge_ring.dart';
import 'package:token_pulse/widgets/pulse_trace.dart';
import 'package:token_pulse/widgets/share_bar.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  group('OverviewPage', () {
    testWidgets('renders hero numbers, harness pills, charts, cache ring and heatmap', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repository = FakeRepository();
      final bridge = FakeWidgetBridge();

      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repository, bridge: bridge));

      // Hero card
      expect(find.byKey(const ValueKey<String>('overview-hero')), findsOneWidget);
      expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-tokens'))), '128K');
      expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-cost'))), r'$1.23');
      expect(find.text('今日 Token'), findsOneWidget);
      expect(find.text('tokens'), findsOneWidget);
      expect(find.text('刚刚更新'), findsOneWidget);
      expect(find.text('等效成本'), findsOneWidget);
      expect(find.text('调用事件'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('覆盖定价事件'), findsOneWidget);
      expect(find.text('40'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('overview-pulse-trace')), findsOneWidget);
      expect(find.byType(PulseTrace), findsWidgets);

      // Live status pill (no SSE event received yet)
      expect(find.byKey(const ValueKey<String>('overview-live-status')), findsOneWidget);
      expect(find.text('实时未连接'), findsOneWidget);

      // Cache hit instrument (tick-ring gauge, not a pie chart)
      await scrollTo(tester, find.byKey(const ValueKey<String>('overview-cache')));
      expect(find.text('Cache 命中率'), findsOneWidget);
      expect(find.byType(GaugeRing), findsOneWidget);
      expect(find.byType(PieChart), findsNothing);
      expect(find.text('64%'), findsOneWidget);
      expect(find.text('命中率'), findsOneWidget);
      expect(find.text('复用 Token / 总 Token'), findsOneWidget);
      final cacheCard = find.byKey(const ValueKey<String>('overview-cache'));
      Finder inCache(String text) => find.descendant(of: cacheCard, matching: find.text(text));
      expect(inCache('Cache 读取'), findsOneWidget);
      expect(inCache('60K'), findsOneWidget);
      expect(inCache('新鲜输入'), findsOneWidget);
      expect(inCache('30K'), findsOneWidget);
      expect(inCache('Cache 写入'), findsOneWidget);
      expect(inCache('4K'), findsOneWidget);

      // Instrument row: input:output ratio bar and token composition.
      await scrollTo(tester, find.byKey(const ValueKey<String>('overview-ratio')));
      expect(find.text('输入 : 输出'), findsOneWidget);
      expect(find.text('输入 / 输出 = 3.75'), findsOneWidget);
      await scrollTo(tester, find.byKey(const ValueKey<String>('overview-composition')));
      expect(find.text('Token 构成'), findsOneWidget);
      expect(find.byType(StackedShareBar), findsWidgets);

      // 24h trend chart
      await scrollTo(tester, find.byKey(const ValueKey<String>('overview-trend')));
      expect(find.text('24 小时消耗'), findsOneWidget);
      expect(find.text('4 个时段'), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
      final lineChart = tester.widget<LineChart>(find.byType(LineChart));
      expect(lineChart.data.lineBarsData, isNotEmpty);
      expect(lineChart.data.lineBarsData.first.spots.map((s) => s.y).toList(), <double>[3200, 6400, 9600, 4800]);

      // Active harness pills
      await scrollTo(tester, find.byKey(const ValueKey<String>('overview-harness-pill-claude-code')));
      expect(find.text('活跃 Harness'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('overview-harness-pill-codex')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('overview-harness-pill-gemini-cli')), findsOneWidget);
      expect(find.text('Claude Code'), findsOneWidget);
      expect(find.text('Codex CLI'), findsOneWidget);
      expect(find.text('Gemini CLI'), findsOneWidget);
      expect(find.text('76.8K'), findsOneWidget);
      expect(find.text('38.4K'), findsOneWidget);
      expect(find.text('12.8K'), findsOneWidget);

      // Yearly heatmap
      await scrollTo(tester, find.byKey(const ValueKey<String>('overview-heatmap')));
      expect(find.text('年度活跃热力图'), findsOneWidget);
      expect(find.text('2026 年 · 累计 125K tokens · 活跃 4 天'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('heatmap-cell-2026-01-01')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('heatmap-cell-2026-01-05')), findsOneWidget);

      // WidgetKit bridge received the snapshot after a successful refresh
      expect(bridge.snapshots, isNotEmpty);
      final snapshot = bridge.snapshots.last;
      expect(snapshot.todayTokens, 128000);
      expect(snapshot.todayCostUsd, 1.23);
      expect(snapshot.todayCacheHitRate, 0.64);
      expect(snapshot.topHarnessId, 'claude-code');
      expect(snapshot.topHarnessName, 'Claude Code');
      expect(snapshot.topHarnessTokens, 76800);
      expect(snapshot.topModelName, 'claude-sonnet-4');
      expect(snapshot.topModelTokens, 74000);
      expect(snapshot.updatedAt, DateTime(2026, 3, 15, 10));
    });

    testWidgets('shows offline banner with last sync time for stale cache and skips widget sync', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repository = FakeRepository(
        summary: RepositoryResult(data: results.summary(), stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 30)),
        overview: RepositoryResult(data: results.overview(), stale: true, fetchedAt: DateTime(2026, 3, 15, 9, 0)),
        heatmap: RepositoryResult(data: results.heatmap(), stale: true, fetchedAt: DateTime(2026, 3, 15, 8, 0)),
      );
      final bridge = FakeWidgetBridge();

      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repository, bridge: bridge));

      expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
      expect(find.textContaining('最后同步：'), findsOneWidget);
      expect(find.textContaining('03-15 09:30'), findsOneWidget);
      expect(find.text('缓存快照'), findsOneWidget);
      expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-tokens'))), '128K');
      expect(bridge.snapshots, isEmpty);
    });

    testWidgets('shows error state and retries when the summary request fails', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repository = FakeRepository();
      repository.summaryError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);

      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repository));

      expect(find.text('加载失败'), findsOneWidget);
      expect(find.text('服务器内部错误'), findsOneWidget);
      expect(find.text('重试'), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('overview-hero')), findsNothing);

      repository.summaryError = null;
      await tester.tap(find.text('重试'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey<String>('overview-hero')), findsOneWidget);
      expect(textOf(tester, find.byKey(const ValueKey<String>('overview-today-tokens'))), '128K');
    });

    testWidgets('shows configuration needed view when cloud config is missing', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repository = FakeRepository();

      await pumpPage(
        tester,
        child: const OverviewPage(),
        overrides: testOverrides(prefs: prefs, repository: repository, configStore: InMemoryConfigStore(const AppConfig())),
      );

      expect(find.text('尚未连接云端服务'), findsWidgets);
      expect(find.text('前往设置'), findsWidgets);
      expect(find.byKey(const ValueKey<String>('overview-live-status')), findsNothing);
      expect(repository.calls, isEmpty);
    });

    testWidgets('tracks SSE status and debounces usage events into a refresh', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repository = FakeRepository();
      final controller = StreamController<LiveEvent>();
      addTearDown(controller.close);

      await pumpPage(
        tester,
        child: const OverviewPage(),
        overrides: testOverrides(prefs: prefs, repository: repository, liveEvents: controller.stream),
      );

      expect(find.text('实时未连接'), findsOneWidget);

      controller.add(const LiveEvent(LiveEventKind.hello));
      await tester.pump();
      await tester.pump();
      expect(find.text('实时'), findsOneWidget);

      controller.add(const LiveEvent(LiveEventKind.reconnecting, retryIn: Duration(seconds: 2)));
      await tester.pump();
      await tester.pump();
      expect(find.text('重连中'), findsOneWidget);

      final summaryBefore = repository.calls.where((c) => c == 'summary').length;
      final overviewBefore = repository.calls.where((c) => c == 'harnessOverview').length;
      final devicesBefore = repository.calls.where((c) => c == 'devices').length;
      final heatmapBefore = repository.heatmapCalls;

      controller.add(const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 2, harnessIds: <String>['claude-code'])));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      // Still inside the debounce window: nothing refetched yet.
      expect(repository.calls.where((c) => c == 'summary').length, summaryBefore);

      await tester.pump(const Duration(milliseconds: 500));
      // The connected status pill breathes continuously, so settle the
      // debounced refresh with fixed pumps instead of pumpAndSettle.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('实时'), findsOneWidget);
      expect(repository.calls.where((c) => c == 'summary').length, summaryBefore + 1);
      expect(repository.calls.where((c) => c == 'harnessOverview').length, overviewBefore + 1);
      expect(repository.calls.where((c) => c == 'devices').length, devicesBefore + 1);
      expect(repository.heatmapCalls, heatmapBefore + 1);
    });

    testWidgets('pull-to-refresh refetches summary, overview, heatmap and devices', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repository = FakeRepository();

      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repository));

      final summaryBefore = repository.calls.where((c) => c == 'summary').length;
      final overviewBefore = repository.calls.where((c) => c == 'harnessOverview').length;
      final devicesBefore = repository.devicesCalls;
      final heatmapBefore = repository.heatmapCalls;

      await tester.fling(find.byKey(const ValueKey<String>('overview-list')), const Offset(0, 360), 1200);
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();

      expect(repository.calls.where((c) => c == 'summary').length, summaryBefore + 1);
      expect(repository.calls.where((c) => c == 'harnessOverview').length, overviewBefore + 1);
      expect(repository.devicesCalls, devicesBefore + 1);
      expect(repository.heatmapCalls, heatmapBefore + 1);
    });
  });
}
