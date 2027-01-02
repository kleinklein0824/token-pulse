import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/core/storage/config_store.dart';
import 'package:token_pulse/data/models/budget.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/settings/budget_editor_page.dart';

import '../helpers/fakes.dart';
import '../helpers/pump.dart';

const _localConfig = AppConfig(
  baseUrl: 'http://127.0.0.1:8787/api/v1',
  readToken: 'tp_rd_local',
  mode: AppMode.local,
);

const _cloudConfig = AppConfig(
  baseUrl: 'https://example.test/api/v1',
  readToken: 'test-read-token',
);

BudgetStatusResponse _status() => const BudgetStatusResponse(
      configured: true,
      hasLimits: true,
      tzOffsetMinutes: -420,
      day: BudgetPeriodStatus(
        period: 'day',
        spentTokens: 320000,
        spentUsd: 3.2,
        tokenLimit: 1000000,
        costLimitUsd: 10,
        tokenUsedPct: 32,
        costUsedPct: 32,
        usedPct: 32,
        level: BudgetLevel.ok,
        projectedTokens: 500000,
        projectedUsd: 5,
      ),
      month: BudgetPeriodStatus(
        period: 'month',
        spentTokens: 640000,
        spentUsd: 6.4,
        tokenLimit: 1000000,
        costLimitUsd: 10,
        tokenUsedPct: 64,
        costUsedPct: 64,
        usedPct: 64,
        level: BudgetLevel.ok,
        projectedTokens: 900000,
        projectedUsd: 9,
      ),
      burnRate: BurnRateStatus(
        window15mTokens: 18000,
        window15mTokensPerMin: 1200,
        window15mUsdPerHour: 2.4,
        window60mTokens: 54000,
        window60mTokensPerMin: 900,
        window60mUsdPerHour: 1.8,
      ),
      spike: BudgetSpikeStatus(
        enabled: true,
        multiplier: 3,
        active: false,
        currentTokensPerMin: 1200,
        baselineTokensPerMin: 400,
        ratio: 3,
      ),
    );

BudgetAdminResponse _admin() => const BudgetAdminResponse(
      config: BudgetConfig(
        dailyCostLimitUsd: 10,
        monthlyCostLimitUsd: 200,
        dailyTokenLimit: 1000000,
        warnThresholdPct: 80,
        criticalThresholdPct: 100,
        spikeMultiplier: 3,
        webhooks: <BudgetWebhookConfig>[
          BudgetWebhookConfig(
            id: 'hook-1',
            name: '飞书群',
            kind: 'feishu',
            url: 'https://open.feishu.cn/open-apis/bot/v2/hook/abc',
            secret: 'sec-1',
            cooldownMinutes: 30,
          ),
        ],
      ),
      alerts: <BudgetAlertRecord>[
        BudgetAlertRecord(
          id: 1,
          webhookId: 'hook-1',
          alertKey: 'day:warning:2026-03-15',
          level: 'warning',
          ok: true,
        ),
      ],
    );

String _fieldText(WidgetTester tester, String key) {
  final field = tester.widget<TextField>(find.byKey(ValueKey<String>(key)));
  return field.controller?.text ?? '';
}

void main() {
  testWidgets('local mode loads the admin config without a key, edits limits and saves', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      budgetStatus: RepositoryResult<BudgetStatusResponse>(data: _status(), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    )..budgetAdmin = _admin();

    await pumpPage(
      tester,
      child: const BudgetEditorPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: InMemoryConfigStore(_localConfig)),
    );

    expect(find.byKey(const ValueKey<String>('budget-editor-list')), findsOneWidget);
    expect(repo.budgetAdminCalls, 1);
    expect(repo.lastFetchedAdminKey, isNull, reason: 'local loopback admin needs no key');
    expect(_fieldText(tester, 'budget-input-daily-cost'), '10');
    expect(_fieldText(tester, 'budget-input-monthly-cost'), '200');
    expect(_fieldText(tester, 'budget-input-daily-tokens'), '1000000');
    expect(_fieldText(tester, 'budget-input-warn'), '80');
    expect(_fieldText(tester, 'budget-input-spike'), '3');

    // Live status card: percentages, burn rate and spike monitoring line.
    expect(find.byKey(const ValueKey<String>('budget-status-card')), findsOneWidget);
    expect(textOf(tester, find.byKey(const ValueKey<String>('budget-status-day-badge'))), '32%');
    expect(textOf(tester, find.byKey(const ValueKey<String>('budget-status-month-badge'))), '64%');
    expect(find.textContaining('tok/min'), findsWidgets);
    expect(find.byKey(const ValueKey<String>('budget-status-spike')), findsOneWidget);

    // Editing marks the draft dirty.
    await tester.enterText(find.byKey(const ValueKey<String>('budget-input-daily-cost')), '25');
    await tester.pump();
    expect(find.byKey(const ValueKey<String>('budget-dirty-banner')), findsOneWidget);

    // Save asks for confirmation, then persists the draft.
    await tester.tap(find.byKey(const ValueKey<String>('budget-save')));
    await tester.pumpAndSettle();
    expect(find.text('保存预算与预警配置'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();

    expect(repo.saveBudgetCalls, 1);
    expect(repo.lastSavedAdminKey, isNull);
    expect(repo.savedBudget!.dailyCostLimitUsd, 25);
    expect(repo.savedBudget!.monthlyCostLimitUsd, 200);
    expect(repo.savedBudget!.dailyTokenLimit, 1000000);
    expect(repo.savedBudget!.webhooks.single.id, 'hook-1');
    expect(find.text('预算配置已保存'), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('budget-dirty-banner')), findsNothing);
    expect(_fieldText(tester, 'budget-input-daily-cost'), '25');

    // Saved alert history is listed at the bottom of the editor.
    final alertsCard = find.byKey(const ValueKey<String>('budget-alerts-card'));
    await scrollTo(tester, alertsCard);
    expect(alertsCard, findsOneWidget);
    expect(find.textContaining('hook-1'), findsWidgets);
  });

  testWidgets('local mode tests a saved webhook, adds a dingtalk channel with validation and saves it', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      budgetStatus: RepositoryResult<BudgetStatusResponse>(data: _status(), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    )..budgetAdmin = _admin();

    await pumpPage(
      tester,
      child: const BudgetEditorPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: InMemoryConfigStore(_localConfig)),
    );
    // Test the saved webhook with its draft values.
    final testButton = find.byKey(const ValueKey<String>('budget-webhook-test-hook-1'));
    await scrollTo(tester, testButton);
    expect(find.byKey(const ValueKey<String>('budget-webhook-hook-1')), findsOneWidget);
    await tester.tap(testButton);
    await tester.pumpAndSettle();
    expect(repo.testWebhookCalls, 1);
    final tested = repo.testWebhookRequests.single;
    expect(tested.webhook!.id, 'hook-1');
    expect(tested.webhook!.url, contains('open.feishu.cn'));
    expect(tested.adminKey, isNull);
    expect(find.textContaining('测试成功'), findsOneWidget);

    // Add a new dingtalk channel: empty name is rejected by the dialog first.
    final addButton = find.byKey(const ValueKey<String>('budget-add-webhook'));
    await scrollTo(tester, addButton);
    await tester.tap(addButton);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('webhook-input-error')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('budget-webhook-hook-2')), findsNothing);

    await tester.enterText(find.byKey(const ValueKey<String>('webhook-input-name')), '钉钉告警');
    await tester.tap(find.byKey(const ValueKey<String>('webhook-input-kind-dingtalk')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey<String>('webhook-input-url')), 'https://oapi.dingtalk.com/robot/send?access_token=abc');
    await tester.enterText(find.byKey(const ValueKey<String>('webhook-input-secret')), 'SECxyz');
    await tester.enterText(find.byKey(const ValueKey<String>('webhook-input-cooldown')), '15');
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();

    final newCard = find.byKey(const ValueKey<String>('budget-webhook-hook-2'));
    await scrollTo(tester, newCard);
    expect(newCard, findsOneWidget);
    // Test the unsaved draft channel.
    await tester.tap(find.byKey(const ValueKey<String>('budget-webhook-test-hook-2')));
    await tester.pumpAndSettle();
    expect(repo.testWebhookCalls, 2);
    final draftTest = repo.testWebhookRequests.last;
    expect(draftTest.webhook!.kind, 'dingtalk');
    expect(draftTest.webhook!.secret, 'SECxyz');
    expect(draftTest.webhook!.cooldownMinutes, 15);

    // Save everything from the bottom button.
    final bottomSave = find.byKey(const ValueKey<String>('budget-save-bottom'));
    await scrollTo(tester, bottomSave);
    await tester.tap(bottomSave);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();

    expect(repo.saveBudgetCalls, 1);
    final saved = repo.savedBudget!;
    expect(saved.webhooks, hasLength(2));
    final added = saved.webhooks.last;
    expect(added.id, 'hook-2');
    expect(added.name, '钉钉告警');
    expect(added.kind, 'dingtalk');
    expect(added.secret, 'SECxyz');
    expect(added.cooldownMinutes, 15);
    expect(added.chatId, isNull);
    expect(find.text('预算配置已保存'), findsOneWidget);
  });

  testWidgets('local mode blocks saving when the critical threshold is below the warning threshold', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      budgetStatus: RepositoryResult<BudgetStatusResponse>(data: _status(), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    )..budgetAdmin = _admin();

    await pumpPage(
      tester,
      child: const BudgetEditorPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: InMemoryConfigStore(_localConfig)),
    );

    final warnField = find.byKey(const ValueKey<String>('budget-input-warn'));
    await scrollTo(tester, warnField);
    await tester.enterText(warnField, '95');
    await tester.enterText(find.byKey(const ValueKey<String>('budget-input-critical')), '90');
    await tester.pump();
    final bottomSave = find.byKey(const ValueKey<String>('budget-save-bottom'));
    await scrollTo(tester, bottomSave);
    await tester.tap(bottomSave);
    await tester.pumpAndSettle();

    expect(find.text('严重阈值不能低于预警阈值'), findsOneWidget);
    expect(repo.saveBudgetCalls, 0);
  });

  testWidgets('cloud mode is read-only until the admin key unlocks the editor', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      budgetStatus: RepositoryResult<BudgetStatusResponse>(data: _status(), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    )..budgetAdmin = _admin();

    await pumpPage(
      tester,
      child: const BudgetEditorPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: InMemoryConfigStore(_cloudConfig)),
    );

    expect(find.byKey(const ValueKey<String>('budget-editor-loading')), findsOneWidget);
    expect(find.byKey(const ValueKey<String>('budget-access-card')), findsOneWidget);
    expect(find.text('云端模式 · 需要 Admin Key'), findsOneWidget);
    expect(repo.budgetAdminCalls, 0);

    // Status stays readable without a key.
    expect(textOf(tester, find.byKey(const ValueKey<String>('budget-status-day-badge'))), '32%');

    // Empty key is rejected client-side.
    final unlock = find.byKey(const ValueKey<String>('budget-unlock'));
    await scrollTo(tester, unlock);
    await tester.tap(unlock);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('budget-admin-error')), findsOneWidget);
    expect(find.text('请输入 Admin Key'), findsOneWidget);
    expect(repo.budgetAdminCalls, 0);

    // A key unlocks the editor and is forwarded to admin calls.
    await tester.enterText(find.byKey(const ValueKey<String>('budget-admin-key')), 'adm_secret');
    await tester.tap(unlock);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey<String>('budget-editor-list')), findsOneWidget);
    expect(repo.budgetAdminCalls, 1);
    expect(repo.lastFetchedAdminKey, 'adm_secret');
    expect(_fieldText(tester, 'budget-input-daily-cost'), '10');

    await tester.enterText(find.byKey(const ValueKey<String>('budget-input-daily-cost')), '30');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey<String>('budget-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey<String>('dialog-confirm')));
    await tester.pumpAndSettle();
    expect(repo.saveBudgetCalls, 1);
    expect(repo.lastSavedAdminKey, 'adm_secret');
    expect(repo.savedBudget!.dailyCostLimitUsd, 30);
  });

  testWidgets('cloud mode surfaces admin auth failures and keeps the read-only view', (tester) async {
    setPhoneViewport(tester);
    final prefs = await mockPrefs();
    final repo = FakeRepository(
      budgetStatus: RepositoryResult<BudgetStatusResponse>(data: _status(), stale: false, fetchedAt: DateTime(2026, 3, 15, 10)),
    )..budgetAdminError = const ApiException(
        code: 'unauthorized',
        message: 'invalid admin key',
        statusCode: 401,
        kind: ApiErrorKind.http,
      );

    await pumpPage(
      tester,
      child: const BudgetEditorPage(),
      overrides: testOverrides(prefs: prefs, repository: repo, configStore: InMemoryConfigStore(_cloudConfig)),
    );

    await tester.enterText(find.byKey(const ValueKey<String>('budget-admin-key')), 'wrong');
    final unlock = find.byKey(const ValueKey<String>('budget-unlock'));
    await scrollTo(tester, unlock);
    await tester.tap(unlock);
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey<String>('budget-editor-loading')), findsOneWidget);
    expect(find.text('Admin Key 无效，或当前无权访问预算管理接口'), findsOneWidget);
    expect(repo.budgetAdminCalls, 1);
    expect(repo.lastFetchedAdminKey, 'wrong');
  });
}
