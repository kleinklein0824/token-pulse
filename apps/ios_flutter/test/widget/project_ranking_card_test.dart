import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/projects.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/harnesses/harnesses_page.dart';
import 'package:token_pulse/features/projects/project_ranking_card.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

final String hashA = 'a3f9c1${'0' * 58}';
final String hashB = 'b7d2e4${'0' * 58}';
final String hashC = 'c9e0f1${'0' * 58}';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

Map<String, dynamic> _projectsJson(List<Map<String, dynamic>> projects, {int? totalProjects}) => <String, dynamic>{
      ...projectsJson(),
      'projects': projects,
      'total_projects': ?totalProjects,
    };

RepositoryResult<ProjectOverviewResponse> _result(Map<String, dynamic> json) =>
    RepositoryResult<ProjectOverviewResponse>(data: ProjectOverviewResponse.fromJson(json), stale: false, fetchedAt: DateTime(2026, 3, 15, 10));

Future<void> _pumpCard(WidgetTester tester, FakeRepository repo, {required Map<String, Object> prefsValues}) async {
  final prefs = await mockPrefs(prefsValues);
  await pumpPage(
    tester,
    child: ListView(padding: const EdgeInsets.all(16), children: const <Widget>[ProjectRankingCard()]),
    overrides: testOverrides(prefs: prefs, repository: repo),
  );
}

void main() {
  testWidgets('ranking card renders top projects with anonymized labels and metrics', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final repo = FakeRepository();
    await _pumpCard(tester, repo, prefsValues: const <String, Object>{});

    final card = _key('project-ranking-card');
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('高消耗项目 Top 5')), findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('匿名项目哈希聚合 · 仅存本机别名 · 今日 · 点击设置备注')), findsOneWidget);
    expect(_key('projects-view-all'), findsOneWidget);
    expect(find.descendant(of: _key('projects-view-all'), matching: find.text('查看全部')), findsOneWidget);

    final rowA = _key('project-row-$hashA');
    final rowB = _key('project-row-$hashB');
    final rowC = _key('project-row-$hashC');
    expect(rowA, findsOneWidget);
    expect(rowB, findsOneWidget);
    expect(rowC, findsOneWidget);
    expect(tester.getTopLeft(rowA).dy, lessThan(tester.getTopLeft(rowB).dy));
    expect(tester.getTopLeft(rowB).dy, lessThan(tester.getTopLeft(rowC).dy));

    expect(find.descendant(of: rowA, matching: find.text('PRJ · a3f9c1')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('本机备注')), findsNothing);
    expect(find.descendant(of: rowA, matching: find.text('Claude Code · claude-sonnet-4')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('Cache 64.0% · 节省 \$0.55 · 28 次调用')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('76.8K tokens')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('60.0% · \$0.90')), findsOneWidget);

    expect(find.descendant(of: rowB, matching: find.text('PRJ · b7d2e4')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('Codex CLI · gpt-5.2')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('Cache 50.0% · 节省 \$0.12 · 9 次调用')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('32K tokens')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('25.0% · \$0.25')), findsOneWidget);

    expect(find.descendant(of: rowC, matching: find.text('PRJ · c9e0f1')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text('Gemini CLI · gemini-2.5-pro')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text('Cache 40.0% · 节省 \$0.08 · 5 次调用')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text('19.2K tokens')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text('15.0% · \$0.08')), findsOneWidget);

    expect(find.textContaining(hashA), findsNothing);
  });

  testWidgets('ranking card shows at most five projects sorted by tokens', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1400));
    final projects = <Map<String, dynamic>>[
      for (var i = 1; i <= 6; i++)
        projectUsageJson(
          hashPrefix: 'p0000$i',
          totalTokens: 7000 - i * 1000,
          tokenShare: (7 - i) / 21,
          estimatedCostUsd: 0.1,
          eventCount: i,
          primaryHarness: 'codex',
          primaryModel: 'gpt-5.2',
          primaryVendor: 'openai',
        ),
    ];
    // Put the smallest project first; sorting must still surface p000001..p000005.
    final repo = FakeRepository(projects: _result(_projectsJson(projects.reversed.toList(), totalProjects: 6)));
    await _pumpCard(tester, repo, prefsValues: const <String, Object>{});

    for (var i = 1; i <= 5; i++) {
      expect(_key('project-row-p0000$i${'0' * 58}'), findsOneWidget, reason: 'row $i');
    }
    expect(_key('project-row-p00006${'0' * 58}'), findsNothing);
    expect(_key('projects-view-all'), findsOneWidget);
  });

  testWidgets('tapping a ranking row opens the local alias dialog and saving updates the row', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(
      tester,
      child: ListView(padding: const EdgeInsets.all(16), children: const <Widget>[ProjectRankingCard()]),
      overrides: testOverrides(prefs: prefs, repository: repo),
    );
    expect(repo.projectsCalls, 1);

    await tester.tap(_key('project-row-$hashA'));
    await tester.pumpAndSettle();
    expect(_key('project-alias-dialog'), findsOneWidget);
    expect(find.text('设置本机备注'), findsOneWidget);
    await tester.enterText(_key('project-alias-input'), '个人博客重构');
    await tester.tap(_key('project-alias-save'));
    await tester.pumpAndSettle();

    final rowA = _key('project-row-$hashA');
    expect(find.descendant(of: rowA, matching: find.text('个人博客重构')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('本机备注')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('PRJ · a3f9c1')), findsNothing);
    expect(prefs.getString(AppConstants.uiProjectAliasesKey), contains('个人博客重构'));
    expect(repo.projectsCalls, 1, reason: 'aliases are local-only; no refetch or upload');
    expect(find.descendant(of: _key('project-row-$hashB'), matching: find.text('本机备注')), findsNothing);
  });

  testWidgets('ranking card shows an empty state without view-all when no projects exist', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final repo = FakeRepository(projects: _result(_projectsJson(<Map<String, dynamic>>[], totalProjects: 0)));
    await _pumpCard(tester, repo, prefsValues: const <String, Object>{});

    final card = _key('project-ranking-card');
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('当前时间范围内还没有项目调用记录')), findsOneWidget);
    expect(_key('projects-view-all'), findsNothing);
    expect(_key('project-row-$hashA'), findsNothing);
  });

  testWidgets('HarnessesPage places the ranking card after the harness list', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 844));
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final card = _key('project-ranking-card');
    await scrollTo(tester, card);
    expect(card, findsOneWidget);
    expect(find.descendant(of: card, matching: find.text('高消耗项目 Top 5')), findsOneWidget);
    expect(_key('projects-view-all'), findsOneWidget);
    expect(_key('project-row-$hashA'), findsOneWidget);
    expect(tester.getTopLeft(_key('harness-rank-claude-code')).dy, lessThan(tester.getTopLeft(card).dy));
  });

  testWidgets('HarnessesPage hides the ranking card silently when projects fail to load', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final failing = FakeRepository();
    failing.projectsError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const HarnessesPage(), overrides: testOverrides(prefs: prefs, repository: failing));

    expect(_key('harness-rank-claude-code'), findsOneWidget);
    expect(_key('project-ranking-card'), findsNothing);
    expect(_key('projects-view-all'), findsNothing);
    expect(find.text('加载失败'), findsNothing);
    expect(find.text('服务器内部错误'), findsNothing);
  });
}
