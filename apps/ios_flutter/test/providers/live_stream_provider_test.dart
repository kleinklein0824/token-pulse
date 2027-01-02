import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/data/models/budget.dart';
import 'package:token_pulse/providers/data_providers.dart';
import 'package:token_pulse/providers/live_stream_provider.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  // Riverpod 3 notifies listeners through a scheduler timer, and the config
  // provider resolves asynchronously, so every emit is followed by two pumps:
  // one to flush microtasks and one to let the scheduler timer fire.
  Future<void> emit(WidgetTester tester, StreamController<LiveEvent> controller, LiveEvent event) async {
    controller.add(event);
    await tester.pump();
    await tester.pump();
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    await tester.pump();
  }

  testWidgets('usage events are debounced into a single refresh of the dashboard providers', (tester) async {
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = ProviderContainer(overrides: testOverrides(prefs: prefs, repository: repo, liveEvents: controller.stream), retry: (_, _) => null);
    addTearDown(container.dispose);

    // Keep the controller and the dashboard providers alive.
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(todaySummaryProvider, (_, _) {});
    container.listen(harnessOverviewProvider, (_, _) {});
    container.listen(todayHeatmapProvider, (_, _) {});
    container.listen(devicesProvider, (_, _) {});
    await settle(tester);
    expect(container.read(liveRefreshProvider).connected, isFalse);
    expect(container.read(liveRefreshProvider).message, isNull);

    await emit(tester, controller, const LiveEvent(LiveEventKind.hello));
    expect(container.read(liveRefreshProvider).connected, isTrue);
    expect(container.read(liveRefreshProvider).message, isNull);

    final summaryBefore = repo.summaryRanges.length;
    final overviewBefore = repo.overviewRanges.length;
    final heatmapBefore = repo.heatmapCalls;
    final devicesBefore = repo.devicesCalls;

    // Burst of usage events inside the 700ms debounce window: each one resets the timer.
    await emit(tester, controller, const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 1, harnessIds: ['codex'])));
    await tester.pump(const Duration(milliseconds: 100));
    await emit(tester, controller, const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 2, harnessIds: ['codex'])));
    await tester.pump(const Duration(milliseconds: 100));
    await emit(tester, controller, const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 3, harnessIds: ['claude-code'])));
    await tester.pump(const Duration(milliseconds: 400));

    // 400ms since the last usage event: still inside the 700ms debounce window.
    expect(repo.summaryRanges.length, summaryBefore);
    expect(repo.overviewRanges.length, overviewBefore);
    expect(repo.heatmapCalls, heatmapBefore);
    expect(repo.devicesCalls, devicesBefore);
    expect(container.read(liveRefreshProvider).lastEventAt, isNotNull);

    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.pump();
    expect(repo.summaryRanges.length, summaryBefore + 1);
    expect(repo.overviewRanges.length, overviewBefore + 1);
    expect(repo.heatmapCalls, heatmapBefore + 1);
    expect(repo.devicesCalls, devicesBefore + 1);
  });

  testWidgets('reconnecting, unauthorized and error events update the exposed live status', (tester) async {
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = ProviderContainer(overrides: testOverrides(prefs: prefs, repository: repo, liveEvents: controller.stream), retry: (_, _) => null);
    addTearDown(container.dispose);
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    await settle(tester);

    await emit(tester, controller, const LiveEvent(LiveEventKind.reconnecting, retryIn: Duration(seconds: 2)));
    var status = container.read(liveRefreshProvider);
    expect(status.connected, isFalse);
    expect(status.message, '实时连接中断，2 秒后重连');

    await emit(tester, controller, const LiveEvent(LiveEventKind.unauthorized, error: ApiException(code: 'unauthorized', message: 'Read Token 无效', statusCode: 401, kind: ApiErrorKind.http)));
    status = container.read(liveRefreshProvider);
    expect(status.connected, isFalse);
    expect(status.message, 'Read Token 无效或已失效，请在设置中重新配置');

    await emit(tester, controller, const LiveEvent(LiveEventKind.error, error: ApiException(code: 'internal_error', message: '实时通道异常', statusCode: 500, kind: ApiErrorKind.http)));
    expect(container.read(liveRefreshProvider).message, '实时通道异常');

    await emit(tester, controller, const LiveEvent(LiveEventKind.heartbeat));
    status = container.read(liveRefreshProvider);
    expect(status.connected, isTrue);
    expect(status.message, isNull);
    await tester.pump(const Duration(milliseconds: 10));
  });

  testWidgets('backgrounding the app pauses live updates and cancels a pending debounce; resuming reconnects', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = ProviderContainer(overrides: testOverrides(prefs: prefs, repository: repo, liveEvents: controller.stream), retry: (_, _) => null);
    addTearDown(container.dispose);
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(todaySummaryProvider, (_, _) {});
    container.listen(harnessOverviewProvider, (_, _) {});
    container.listen(todayHeatmapProvider, (_, _) {});
    container.listen(devicesProvider, (_, _) {});
    await settle(tester);

    await emit(tester, controller, const LiveEvent(LiveEventKind.hello));
    expect(container.read(liveRefreshProvider).connected, isTrue);
    final summaryBefore = repo.summaryRanges.length;
    final overviewBefore = repo.overviewRanges.length;

    // A usage event schedules a refresh, then the app goes to background before the debounce fires.
    await emit(tester, controller, const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 1, harnessIds: ['codex'])));
    await tester.pump(const Duration(milliseconds: 100));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    await tester.pump();

    final paused = container.read(liveRefreshProvider);
    expect(paused.connected, isFalse);
    expect(paused.lastEventAt, isNull, reason: 'background resets the live status');
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(repo.summaryRanges.length, summaryBefore, reason: 'pending debounce is cancelled while backgrounded');
    expect(repo.overviewRanges.length, overviewBefore);

    // While paused, events on the old stream are ignored.
    controller.add(const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 5, harnessIds: ['codex'])));
    await tester.pump(const Duration(seconds: 1));
    expect(repo.summaryRanges.length, summaryBefore);

    // Resume: the controller listens again and refreshes after the debounce.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    // Returning to the foreground refreshes dashboard providers with the current timezone.
    final afterResume = repo.summaryRanges.length;
    expect(afterResume, summaryBefore + 1);
    await emit(tester, controller, const LiveEvent(LiveEventKind.hello));
    expect(container.read(liveRefreshProvider).connected, isTrue);
    await emit(tester, controller, const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 7, harnessIds: ['codex'])));
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.summaryRanges.length, afterResume);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.pump();
    expect(repo.summaryRanges.length, afterResume + 1);
    expect(repo.overviewRanges.length, overviewBefore + 2);
  });

  testWidgets('budget events mark the stream connected and refresh budget status without a debounce', (tester) async {
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = ProviderContainer(overrides: testOverrides(prefs: prefs, repository: repo, liveEvents: controller.stream), retry: (_, _) => null);
    addTearDown(container.dispose);

    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(budgetStatusProvider, (_, _) {});
    await settle(tester);
    final budgetBefore = repo.budgetStatusCalls;
    final summaryBefore = repo.summaryRanges.length;

    await emit(tester, controller, const LiveEvent(LiveEventKind.budget, budgetStatus: BudgetStatusResponse(configured: true, hasLimits: true, day: BudgetPeriodStatus(usedPct: 50, level: BudgetLevel.ok))));

    final status = container.read(liveRefreshProvider);
    expect(status.connected, isTrue);
    expect(status.message, isNull);
    expect(status.lastEventAt, isNotNull);
    await settle(tester);
    expect(repo.budgetStatusCalls, budgetBefore + 1, reason: 'budget event invalidates the budget status provider');
    expect(repo.summaryRanges.length, summaryBefore, reason: 'budget events do not re-fetch usage summaries');
  });

  testWidgets('live events are not consumed when no server is configured', (tester) async {
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final overrides = testOverrides(prefs: prefs, repository: repo, configStore: InMemoryConfigStore(const AppConfig()), liveEvents: controller.stream);
    final container = ProviderContainer(overrides: overrides, retry: (_, _) => null);
    addTearDown(container.dispose);
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(todaySummaryProvider, (_, _) {});
    await settle(tester);

    await emit(tester, controller, const LiveEvent(LiveEventKind.hello));
    expect(container.read(liveRefreshProvider).connected, isFalse);
    expect(container.read(liveRefreshProvider).message, isNull);
    expect(repo.calls, isEmpty);
    // Flush the Riverpod scheduler timer scheduled by the provider transitions.
    await settle(tester);
  });
}
