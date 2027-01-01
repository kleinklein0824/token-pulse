import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:token_pulse/core/network/sse.dart';
import 'package:token_pulse/providers/core_providers.dart';
import 'package:token_pulse/providers/data_providers.dart';
import 'package:token_pulse/providers/live_stream_provider.dart';
import 'package:token_pulse/providers/timezone_provider.dart';
import 'package:token_pulse/providers/ui_state_providers.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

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
  testWidgets('monthSummaryProvider requests the local month-to-date custom range', (tester) async {
    final repo = FakeRepository();
    final container = await _container(repo: repo, clock: () => DateTime(2026, 3, 15, 10, 30));
    container.listen(monthSummaryProvider, (_, _) {});
    await _settle(tester);

    expect(repo.summaryRanges, <String>['custom']);
    expect(repo.summaryFroms, <String?>['2026-03-01']);
    expect(repo.summaryTos, <String?>['2026-03-15']);
    expect(container.read(monthSummaryProvider).value?.data.totals.totalTokens, 128000);
  });

  testWidgets('monthSummaryProvider starts and ends on the same day on the first of the month', (tester) async {
    final repo = FakeRepository();
    final container = await _container(repo: repo, clock: () => DateTime(2026, 2, 1, 0, 5));
    container.listen(monthSummaryProvider, (_, _) {});
    await _settle(tester);

    expect(repo.summaryFroms.last, '2026-02-01');
    expect(repo.summaryTos.last, '2026-02-01');
  });

  testWidgets('monthSummaryProvider forwards the active filters', (tester) async {
    final repo = FakeRepository();
    final container = await _container(repo: repo, clock: () => DateTime(2026, 3, 15, 10));
    container.read(filtersProvider.notifier).setHarness('codex');
    container.listen(monthSummaryProvider, (_, _) {});
    await _settle(tester);

    expect(repo.summaryRanges, <String>['custom']);
    expect(repo.summaryHarnesses, <String?>['codex']);
    expect(repo.summaryFroms.last, '2026-03-01');
    expect(repo.summaryTos.last, '2026-03-15');
  });

  testWidgets('SSE usage refresh refetches monthSummaryProvider after the debounce', (tester) async {
    final repo = FakeRepository();
    final controller = StreamController<LiveEvent>.broadcast();
    addTearDown(controller.close);
    final container = await _container(repo: repo, clock: () => DateTime(2026, 3, 15, 10), liveEvents: controller.stream);
    container.listen<LiveStatus>(liveRefreshProvider, (_, _) {});
    container.listen(monthSummaryProvider, (_, _) {});
    await _settle(tester);
    final before = repo.summaryRanges.length;
    expect(before, 1);

    controller.add(const LiveEvent(LiveEventKind.usage, usage: LiveUsageEvent(inserted: 1, harnessIds: ['codex'])));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(repo.summaryRanges.length, before, reason: 'still inside the 700ms debounce window');
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump();
    await tester.pump();
    await _settle(tester);

    expect(repo.summaryRanges.length, before + 1);
    expect(repo.summaryRanges.last, 'custom');
    expect(repo.summaryFroms.last, '2026-03-01');
    expect(repo.summaryTos.last, '2026-03-15');
  });

  testWidgets('month boundaries follow local timezone rollover and refetch on offset change', (tester) async {
    final repo = FakeRepository();
    var now = DateTime(2026, 3, 31, 23, 30);
    var offset = -480;
    final container = await _container(
      repo: repo,
      clock: () => now,
      overrides: <Override>[
        timezoneOffsetResolverProvider.overrideWithValue((DateTime instant) => offset),
      ],
    );
    container.listen(monthSummaryProvider, (_, _) {});
    await _settle(tester);
    expect(container.read(timezoneOffsetProvider), -480);
    expect(repo.summaryFroms.last, '2026-03-01');
    expect(repo.summaryTos.last, '2026-03-31');
    final before = repo.summaryRanges.length;

    now = DateTime(2026, 4, 1, 0, 15);
    offset = 60;
    container.read(timezoneOffsetProvider.notifier).checkNow();
    await _settle(tester);

    expect(container.read(timezoneOffsetProvider), 60);
    expect(repo.summaryRanges.length, before + 1);
    expect(repo.summaryRanges.last, 'custom');
    expect(repo.summaryFroms.last, '2026-04-01');
    expect(repo.summaryTos.last, '2026-04-01');
  });
}
