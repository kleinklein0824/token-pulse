import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/brand/brand_registry.dart';
import 'package:token_pulse/data/models/summary.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/harnesses/harness_detail_page.dart';
import 'package:token_pulse/features/harnesses/harnesses_page.dart';
import 'package:token_pulse/features/models/models_page.dart';
import 'package:token_pulse/features/overview/overview_page.dart';
import 'package:token_pulse/widgets/brand_logo.dart';
import 'package:token_pulse/widgets/detail_header.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

void main() {
  group('Brand registry', () {
    test('covers every harness and vendor with a bundled asset', () {
      expect(harnessBrands.length, 36);
      expect(vendorBrands.length, 28);
      final manifest = File('assets/brands/manifest.json');
      expect(manifest.existsSync(), isTrue);
      for (final entry in <String, BrandMark>{...harnessBrands, ...vendorBrands}.entries) {
        final mark = entry.value;
        expect(mark.id, isNotEmpty);
        expect(mark.asset, startsWith('assets/brands/'));
        expect(File(mark.asset).existsSync(), isTrue, reason: 'missing asset for ${entry.key}: ${mark.asset}');
        expect(mark.colorHex, matches(RegExp(r'^#[0-9A-F]{6}$')));
        expect(mark.monogram, isNotEmpty);
        expect(mark.fallback, mark.sourceType == 'generated-fallback');
      }
    });

    test('unknown ids fall back to generic marks instead of throwing', () {
      expect(brandForHarness('totally-unknown').id, 'generic-hook');
      expect(brandForHarness('totally-unknown').fallback, isTrue);
      expect(brandForVendor('totally-unknown').id, 'unknown');
      expect(brandForHarnessOrNull('nope'), isNull);
      expect(brandForVendorOrNull('nope'), isNull);
      expect(brandForHarness('claude-code').asset, 'assets/brands/harness/claude-code.svg');
      expect(brandForVendor('anthropic').isSvg, isTrue);
      expect(brandForHarness('deepseek-harness').isSvg, isFalse);
    });
  });

  group('BrandLogo widget', () {
    Future<void> pumpLogo(WidgetTester tester, BrandMark mark, {double size = 32}) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: Center(child: BrandLogo(mark: mark, size: size))),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders SVG and PNG assets without errors', (tester) async {
      await pumpLogo(tester, brandForHarness('claude-code'));
      expect(tester.takeException(), isNull);
      expect(find.byType(SvgPicture), findsOneWidget);
      expect(find.byType(BrandLogo), findsOneWidget);

      await pumpLogo(tester, brandForHarness('deepseek-harness'));
      expect(tester.takeException(), isNull);
      expect(find.byType(Image), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);
    });

    testWidgets('renders monogram tile for generated fallback marks', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpLogo(tester, brandForVendor('relay-custom'));
      expect(tester.takeException(), isNull);
      expect(find.text('RC'), findsOneWidget);
      expect(find.byType(SvgPicture), findsNothing);
      expect(find.byType(Image), findsNothing);
      final semantics = tester.getSemantics(find.byType(BrandLogo));
      expect(semantics.label, contains('relay-custom'));
      handle.dispose();
    });
  });

  group('Brand logos in lists', () {
    testWidgets('overview harness pills, harness ranking and models page show logos', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repo = FakeRepository();
      await pumpPage(tester, child: const OverviewPage(), overrides: testOverrides(prefs: prefs, repository: repo));
      final claudePill = find.byKey(const ValueKey<String>('overview-harness-pill-claude-code'));
      await scrollTo(tester, claudePill);
      expect(find.descendant(of: claudePill, matching: find.byType(BrandLogo)), findsOneWidget);
      expect(find.descendant(of: claudePill, matching: find.byType(SvgPicture)), findsOneWidget);
      expect(tester.takeException(), isNull);

      await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));
      final claudeRow = find.byKey(const ValueKey<String>('harness-rank-claude-code'));
      expect(find.descendant(of: claudeRow, matching: find.byType(BrandLogo)), findsOneWidget);
      expect(tester.takeException(), isNull);

      await pumpPage(tester, child: const ModelsPage(), overrides: testOverrides(prefs: prefs, repository: repo));
      await tester.tap(find.byKey(const ValueKey<String>('models-view-vendor')));
      await tester.pumpAndSettle();
      final vendorCard = find.byKey(const ValueKey<String>('vendor-overview-card-anthropic'));
      await scrollTo(tester, vendorCard);
      expect(find.descendant(of: vendorCard, matching: find.byType(BrandLogo)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('harness detail header shows the harness mark and vendor rows show vendor marks', (tester) async {
      setPhoneViewport(tester);
      final prefs = await mockPrefs();
      final repo = FakeRepository(harnessSummary: RepositoryResult<SummaryResponse>(
        data: SummaryResponse.fromJson(summaryJson(totalTokens: 76800, estimatedCostUsd: 0.90, cacheReadTokens: 48000, inputTokens: 18000, outputTokens: 4800, eventCount: 20)),
        stale: false,
        fetchedAt: DateTime(2026, 3, 15, 10),
      ));
      await pumpPage(tester, child: const HarnessDetailPage(harnessId: 'claude-code'), overrides: testOverrides(prefs: prefs, repository: repo));
      expect(find.byType(BrandLogo), findsWidgets);
      expect(find.descendant(of: find.byType(DetailHeader), matching: find.byType(BrandLogo)), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('brand logos fit on a 320px phone at 1.3x text scale', (tester) async {
      setPhoneViewport(tester, logicalSize: const Size(320, 568));
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final prefs = await mockPrefs();
      final repo = FakeRepository();
      for (final page in const <Widget>[OverviewPage(), HarnessesPage(), ModelsPage()]) {
        await pumpPage(tester, child: page, overrides: testOverrides(prefs: prefs, repository: repo));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'overflow on ${page.runtimeType} at 320px');
      }
    });
  });
}
