import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/data/models/heatmap.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/data_providers.dart';
import 'package:token_pulse/providers/live_stream_provider.dart';
import 'package:token_pulse/providers/timezone_provider.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

/// Mirrors how the yearly heatmap UI watches both providers together.
final _yearlyHeatmapProvider = Provider<AsyncValue<RepositoryResult<HeatmapResponse>>>((ref) {
  final year = ref.watch(selectedHeatmapYearProvider);
  return ref.watch(heatmapForYearProvider(year));
});

RepositoryResult<HeatmapYearsResponse> _yearsFromJson(List<int> years) => RepositoryResult<HeatmapYearsResponse>(
      data: HeatmapYearsResponse.fromJson(<String, dynamic>{'years': years}),
      stale: false,
      fetchedAt: DateTime(2026, 3, 15, 10),
    );

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 20));
  await tester.pump();
}

Future<ProviderContainer> _container({
  required FakeRepository repo,
  DateTime Function()? clock,
  Stream<LiveEvent>? liveEvents,
  List<Override> overrides = const <Override>[],
}) async {
  final prefs = await mockPrefs();
  final container = ProviderContainer(
    overrides: <Override>[
      ...testOverrides(prefs: prefs, repository: repo, liveEvents: liveEvents),
      nowProvider.overrideWithValue(clock ?? () => DateTime(2026, 3, 15, 10)),
      ...overrides,
    ],
    retry: (_, _) => null,
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  testWidgets('heatmapYearsProvider merges the current year and sorts newest first', (tester) async {
    final repo = FakeRepository()..heatmapYears = _yearsFromJson(<int>[2023, 2025, 2024, 2025]);
    final container = await _container(repo: repo);
    container.listen(heatmapYearsProvider, (_, _) {});
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    container.listen(_yearlyHeatmapProvider, (_, _) {});
    await _settle(tester);

    expect(container.read(heatmapYearsProvider).value, <int>[2026, 2025, 2024, 2023]);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(repo.heatmapRequestedYears, <int>[2026]);
    expect(container.read(_yearlyHeatmapProvider).value?.data.year, 2026);
  });

  testWidgets('selected year defaults to current year and remembers valid selections', (tester) async {
    final repo = FakeRepository();
    final container = await _container(repo: repo);
    container.listen(heatmapYearsProvider, (_, _) {});
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    container.listen(_yearlyHeatmapProvider, (_, _) {});
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(repo.heatmapRequestedYears, <int>[2026]);

    container.read(selectedHeatmapYearProvider.notifier).select(2024);
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2024);
    expect(repo.heatmapRequestedYears.last, 2024);

    // Unavailable year falls back to the current year.
    container.read(selectedHeatmapYearProvider.notifier).select(1999);
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(container.read(_yearlyHeatmapProvider).value?.data.year, 2026);
    // 2026 was already loaded before, so its provider result is reused; SSE,
    // timezone or filter changes invalidate the family when freshness matters.
    expect(repo.heatmapRequestedYears, <int>[2026, 2024]);

    // Selecting the same year again does not trigger another request.
    final callsBefore = repo.heatmapCalls;
    container.read(selectedHeatmapYearProvider.notifier).select(2026);
    await _settle(tester);
    expect(repo.heatmapCalls, callsBefore);
  });

  testWidgets('selection falls back to the newest available year when current year is unavailable', (tester) async {
    final repo = FakeRepository();
    final container = await _container(
      repo: repo,
      overrides: <Override>[
        heatmapYearsProvider.overrideWith((ref) async => const <int>[2023, 2022]),
      ],
    );
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2023);

    container.read(selectedHeatmapYearProvider.notifier).select(2021);
    expect(container.read(selectedHeatmapYearProvider), 2023);
    container.read(selectedHeatmapYearProvider.notifier).select(2022);
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2022);
  });

  testWidgets('heatmapYearsProvider degrades to local fallback years when the endpoint fails or is empty', (tester) async {
    final repo = FakeRepository();
    repo.heatmapYearsError = const ApiException(code: 'network_error', message: 'offline', kind: ApiErrorKind.network);
    final container = await _container(repo: repo);
    container.listen(heatmapYearsProvider, (_, _) {});
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    await _settle(tester);
    expect(container.read(heatmapYearsProvider).hasError, isFalse);
    expect(container.read(heatmapYearsProvider).value, <int>[2026, 2025, 2024, 2023, 2022, 2021]);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(repo.heatmapYearsCalls, 1);

    repo.heatmapYearsError = null;
    repo.heatmapYears = RepositoryResult<HeatmapYearsResponse>(
      data: const HeatmapYearsResponse(),
      stale: false,
      fetchedAt: DateTime(2026, 3, 15, 10),
    );
    container.invalidate(heatmapYearsProvider);
    await _settle(tester);
    expect(container.read(heatmapYearsProvider).value, <int>[2026, 2025, 2024, 2023, 2022, 2021]);
    expect(repo.heatmapYearsCalls, 2);
  });

  testWidgets('SSE usage refresh reloads years and selected heatmap while keeping the selection', (tester) async {
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = await _container(repo: repo, liveEvents: controller.stream);
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(heatmapYearsProvider, (_, _) {});
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    container.listen(_yearlyHeatmapProvider, (_, _) {});
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(repo.heatmapYearsCalls, 1);
    expect(repo.heatmapCalls, 1);

    container.read(selectedHeatmapYearProvider.notifier).select(2025);
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2025);
    expect(repo.heatmapRequestedYears.last, 2025);
    final heatmapCallsBefore = repo.heatmapCalls;
    final yearCallsBefore = repo.heatmapYearsCalls;

    controller.add(const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 1, harnessIds: ['codex'])));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.heatmapCalls, heatmapCallsBefore, reason: 'still inside the 700ms debounce window');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.pump();
    await _settle(tester);

    expect(repo.heatmapYearsCalls, yearCallsBefore + 1);
    expect(repo.heatmapCalls, heatmapCallsBefore + 1);
    expect(container.read(selectedHeatmapYearProvider), 2025);
    expect(repo.heatmapRequestedYears.last, 2025);
  });

  testWidgets('selection falls back when a refreshed year list no longer contains it', (tester) async {
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = await _container(repo: repo, liveEvents: controller.stream);
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(heatmapYearsProvider, (_, _) {});
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    container.listen(_yearlyHeatmapProvider, (_, _) {});
    await _settle(tester);
    container.read(selectedHeatmapYearProvider.notifier).select(2025);
    await _settle(tester);
    expect(container.read(selectedHeatmapYearProvider), 2025);

    repo.heatmapYears = _yearsFromJson(<int>[2024]);
    controller.add(const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 1, harnessIds: ['codex'])));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 720));
    await tester.pump();
    await tester.pump();
    await _settle(tester);

    expect(container.read(heatmapYearsProvider).value, <int>[2026, 2024]);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(repo.heatmapRequestedYears.last, 2026);
  });

  testWidgets('timezone rollover updates the year list and selects the new current year', (tester) async {
    final repo = FakeRepository();
    var now = DateTime(2026, 12, 31, 10);
    var offset = -480;
    final container = await _container(
      repo: repo,
      clock: () => now,
      overrides: <Override>[
        timezoneOffsetResolverProvider.overrideWithValue((DateTime instant) => offset),
      ],
    );
    container.listen(heatmapYearsProvider, (_, _) {});
    container.listen(selectedHeatmapYearProvider, (_, _) {});
    container.listen(_yearlyHeatmapProvider, (_, _) {});
    await _settle(tester);
    expect(container.read(timezoneOffsetProvider), -480);
    expect(container.read(selectedHeatmapYearProvider), 2026);
    expect(repo.heatmapRequestedYears.last, 2026);

    now = DateTime(2027, 1, 1, 2);
    offset = 480;
    container.read(timezoneOffsetProvider.notifier).checkNow();
    await _settle(tester);
    expect(container.read(timezoneOffsetProvider), 480);
    expect(container.read(heatmapYearsProvider).value, <int>[2027, 2026, 2025, 2024]);
    expect(container.read(selectedHeatmapYearProvider), 2027);
    expect(repo.heatmapRequestedYears.last, 2027);
    expect(repo.heatmapYearsCalls, 2);
  });
}
