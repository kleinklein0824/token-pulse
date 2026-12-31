import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/data_providers.dart';
import 'package:token_pulse/providers/live_stream_provider.dart';
import 'package:token_pulse/providers/timezone_provider.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

void main() {
  testWidgets('timezone change refetches every time-bucketed provider with the new offset', (tester) async {
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    var now = DateTime(2026, 12, 31, 10, 0);
    var offset = -480;
    final container = ProviderContainer(
      overrides: [
        ...testOverrides(prefs: prefs, repository: repo),
        nowProvider.overrideWithValue(() => now),
        timezoneOffsetResolverProvider.overrideWithValue((DateTime instant) => offset),
      ],
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    container.listen(todaySummaryProvider, (_, _) {});
    container.listen(summaryRangeProvider('7d'), (_, _) {});
    container.listen(harnessOverviewProvider, (_, _) {});
    container.listen(modelOverviewProvider, (_, _) {});
    container.listen(vendorOverviewProvider, (_, _) {});
    container.listen(todayHeatmapProvider, (_, _) {});
    container.listen(modelVendorsProvider(const ModelVendorsQuery(canonicalModel: 'deepseek-chat', range: 'today')), (_, _) {});
    container.listen(harnessSummaryProvider(const HarnessSummaryQuery(harnessId: 'deepseek-harness', range: 'today')), (_, _) {});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(container.read(timezoneOffsetProvider), -480);
    final summaryCalls = repo.summaryRanges.length;
    final overviewCalls = repo.overviewRanges.length;
    final modelCalls = repo.modelOverviewRanges.length;
    final vendorCalls = repo.vendorOverviewRanges.length;
    final heatmapCalls = repo.heatmapCalls;
    final vendorsCalls = repo.modelVendorRanges.length;
    expect(summaryCalls, greaterThanOrEqualTo(2));
    expect(vendorsCalls, 1);

    // Simulate flying / VPN timezone switch to UTC+8 while the app stays open.
    now = DateTime(2027, 1, 1, 2, 0);
    offset = 480;
    container.read(timezoneOffsetProvider.notifier).checkNow();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.pump();
    expect(container.read(timezoneOffsetProvider), 480);
    expect(repo.summaryRanges.length, greaterThan(summaryCalls));
    expect(repo.overviewRanges.length, overviewCalls + 1);
    expect(repo.modelOverviewRanges.length, modelCalls + 1);
    expect(repo.vendorOverviewRanges.length, vendorCalls + 1);
    expect(repo.heatmapCalls, heatmapCalls + 1);
    expect(repo.modelVendorRanges.length, vendorsCalls + 1);
    // Heatmap now uses the local year of the new timezone.
    expect(repo.calls.where((c) => c == 'heatmap').length, 2);

    // Calling checkNow with an unchanged offset does not trigger any refetch.
    container.read(timezoneOffsetProvider.notifier).checkNow();
    await tester.pump();
    expect(repo.overviewRanges.length, overviewCalls + 1);
  });

  testWidgets('resuming the app refreshes data and rechecks the timezone', (tester) async {
    addTearDown(() => tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed));
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    final container = ProviderContainer(
      overrides: testOverrides(
        prefs: prefs,
        repository: repo,
        configStore: InMemoryConfigStore(const AppConfig(baseUrl: 'https://example.test/api/v1', readToken: 'read-token')),
      ),
      retry: (_, _) => null,
    );
    addTearDown(container.dispose);
    container.listen(todaySummaryProvider, (_, _) {});
    container.listen(liveRefreshProvider, (_, _) {});
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    final before = repo.summaryRanges.length;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(repo.summaryRanges.length, before + 1);
  });
}
