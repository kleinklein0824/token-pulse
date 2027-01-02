import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod/misc.dart' show Override;
import 'package:token_pulse/app.dart';
import 'package:token_pulse/services/card_exporter.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

class _FakeCardExporter extends CardExporter {
  _FakeCardExporter({this.copyResult = true});

  bool copyResult;
  String? downloadResult = '/tmp/tokenpulse-card.png';
  bool failCapture = false;
  int captureCalls = 0;
  int copyCalls = 0;
  int downloadCalls = 0;
  GlobalKey? lastKey;
  Uint8List? lastBytes;
  String? lastFileName;
  void Function()? onCapture;

  @override
  Future<Uint8List> capturePng(
    GlobalKey boundaryKey, {
    double pixelRatio = 3.0,
  }) async {
    captureCalls++;
    lastKey = boundaryKey;
    onCapture?.call();
    if (failCapture) throw StateError('capture failed');
    lastBytes = Uint8List.fromList(<int>[137, 80, 78, 71, 13, 10, 26, 10]);
    return lastBytes!;
  }

  @override
  Future<bool> copyPng(Uint8List bytes) async {
    copyCalls++;
    return copyResult;
  }

  @override
  Future<String?> downloadPng(Uint8List bytes, String fileName) async {
    downloadCalls++;
    lastFileName = fileName;
    return downloadResult;
  }
}

void main() {
  Future<_FakeCardExporter> pumpWithExporter(
    WidgetTester tester,
    _FakeCardExporter exporter, {
    Size logicalSize = const Size(390, 844),
  }) async {
    setPhoneViewport(tester, logicalSize: logicalSize);
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await tester.pumpWidget(
      ProviderScope(
        overrides: <Override>[
          ...testOverrides(prefs: prefs, repository: repo),
          cardExporterProvider.overrideWithValue(exporter),
        ],
        child: const TokenPulseApp(),
      ),
    );
    await tester.pumpAndSettle();
    return exporter;
  }

  testWidgets('usage island copies and downloads the lifted card as PNG', (
    WidgetTester tester,
  ) async {
    final _FakeCardExporter exporter = _FakeCardExporter();
    await pumpWithExporter(tester, exporter);
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey<String>('usage-island-copy')));
    await tester.pumpAndSettle();
    expect(exporter.captureCalls, 1);
    expect(exporter.copyCalls, 1);
    expect(exporter.lastKey?.currentContext, isNotNull);
    expect(exporter.lastBytes?.sublist(0, 4), <int>[137, 80, 78, 71]);
    expect(
      find.byKey(const ValueKey<String>('usage-island-export-notice')),
      findsOneWidget,
    );
    expect(find.text('已复制卡片图片到剪贴板'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 2700));
    expect(
      find.byKey(const ValueKey<String>('usage-island-export-notice')),
      findsNothing,
    );

    exporter.downloadResult = '/home/me/Downloads/tokenpulse-day.png';
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-download')),
    );
    await tester.pumpAndSettle();
    expect(exporter.downloadCalls, 1);
    expect(exporter.lastFileName, startsWith('tokenpulse-day-'));
    expect(exporter.lastFileName, endsWith('.png'));
    expect(
      find.text('已保存卡片图片：/home/me/Downloads/tokenpulse-day.png'),
      findsOneWidget,
    );
    await tester.pump(const Duration(milliseconds: 2700));

    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-tab-month')),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-download')),
    );
    await tester.pumpAndSettle();
    expect(exporter.downloadCalls, 2);
    expect(exporter.lastFileName, startsWith('tokenpulse-month-'));
    expect(exporter.lastFileName, endsWith('.png'));
    await tester.pump(const Duration(milliseconds: 2700));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'usage island reports copy refusal, failed capture and failed download',
    (WidgetTester tester) async {
      final _FakeCardExporter exporter = _FakeCardExporter(copyResult: false);
      await pumpWithExporter(tester, exporter);
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey<String>('usage-island-copy')));
      await tester.pumpAndSettle();
      expect(find.text('当前环境无法复制图片，可改用下载 PNG'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2700));

      exporter.failCapture = true;
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-download')),
      );
      await tester.pumpAndSettle();
      expect(find.text('导出图片失败，请稍后重试'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2700));

      exporter
        ..failCapture = false
        ..downloadResult = null;
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-download')),
      );
      await tester.pumpAndSettle();
      expect(find.text('下载失败，请稍后重试'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2700));
    },
  );

  testWidgets('usage island header with export actions fits a 320px phone', (
    WidgetTester tester,
  ) async {
    final _FakeCardExporter exporter = _FakeCardExporter();
    await pumpWithExporter(tester, exporter, logicalSize: const Size(320, 568));
    await tester.tap(
      find.byKey(const ValueKey<String>('usage-island-compact')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.byKey(const ValueKey<String>('usage-island-copy')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('usage-island-download')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('usage-island-refresh')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey<String>('usage-island-collapse')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey<String>('usage-island-copy')));
    await tester.pumpAndSettle();
    expect(exporter.copyCalls, 1);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 2700));
  });

  testWidgets(
    'summary poster exports a clean weekly PNG with poster filename',
    (WidgetTester tester) async {
      final _FakeCardExporter exporter = _FakeCardExporter();
      await pumpWithExporter(tester, exporter);
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-compact')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-template-summary')),
      );
      await tester.pumpAndSettle();
      var sawHiddenControls = false;
      exporter.onCapture = () {
        sawHiddenControls =
            find
                .byKey(const ValueKey<String>('usage-island-template-summary'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-template-receipt'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-copy'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-download'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-refresh'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-collapse'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-tab-week'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-tab-month'))
                .evaluate()
                .isEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-logo'))
                .evaluate()
                .isNotEmpty &&
            find
                .byKey(const ValueKey<String>('usage-island-poster-trend'))
                .evaluate()
                .isNotEmpty;
      };
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-download')),
      );
      await tester.pumpAndSettle();
      expect(sawHiddenControls, isTrue);
      expect(exporter.downloadCalls, 1);
      expect(exporter.lastFileName, startsWith('tokenpulse-poster-week-'));
      expect(exporter.lastFileName, endsWith('.png'));
      expect(find.textContaining('已保存卡片图片：'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 2700));
      // After the snapshot the interactive controls come back.
      expect(
        find.byKey(const ValueKey<String>('usage-island-template-summary')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey<String>('usage-island-copy')),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-tab-month')),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey<String>('usage-island-download')),
      );
      await tester.pumpAndSettle();
      expect(exporter.downloadCalls, 2);
      expect(exporter.lastFileName, startsWith('tokenpulse-poster-month-'));
      await tester.pump(const Duration(milliseconds: 2700));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('CardExporter renders a real PNG from a repaint boundary', (
    WidgetTester tester,
  ) async {
    final GlobalKey key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: Container(
              width: 120,
              height: 80,
              color: const Color(0xFF101922),
              child: const Center(child: Text('TP')),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final Uint8List? bytes = await tester.runAsync(
      () => const CardExporter().capturePng(key, pixelRatio: 2.0),
    );
    expect(bytes, isNotNull);
    expect(bytes!.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    expect(bytes.length, greaterThan(100));
  });
}
