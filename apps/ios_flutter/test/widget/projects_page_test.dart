import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:token_pulse/core/constants/app_constants.dart';
import 'package:token_pulse/core/errors/api_exception.dart';
import 'package:token_pulse/data/models/projects.dart';
import 'package:token_pulse/data/repository.dart';
import 'package:token_pulse/features/projects/projects_page.dart';

import '../helpers/fakes.dart';
import '../helpers/fixtures.dart';
import '../helpers/pump.dart';

final String hashA = 'a3f9c1${'0' * 58}';
final String hashB = 'b7d2e4${'0' * 58}';
final String hashC = 'c9e0f1${'0' * 58}';

Finder _key(String value) => find.byKey(ValueKey<String>(value));

RepositoryResult<ProjectOverviewResponse> _projectsResult(Map<String, dynamic> json) =>
    RepositoryResult<ProjectOverviewResponse>(data: ProjectOverviewResponse.fromJson(json), stale: false, fetchedAt: DateTime(2026, 3, 15, 10));

Map<String, dynamic> _withProjects(List<Map<String, dynamic>> projects, {int? totalProjects}) => <String, dynamic>{
      ...projectsJson(),
      'projects': projects,
      'total_projects': ?totalProjects,
    };

void main() {
  testWidgets('ProjectsPage renders overall totals, sorts by total tokens and shows anonymized metrics', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final raw = (projectsJson()['projects'] as List<dynamic>).cast<Map<String, dynamic>>();
    final repo = FakeRepository(projects: _projectsResult(_withProjects(raw.reversed.toList())));
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(repo.projectsCalls, 1);
    expect(repo.projectsRanges, ['today']);
    expect(find.text('项目效率排行'), findsOneWidget);
    expect(find.text('匿名项目哈希聚合 · 仅存本机别名 · 今日'), findsOneWidget);

    final overall = _key('projects-overall-card');
    expect(overall, findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('总 Token')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('128K')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('128,000 tokens')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('估算花费')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text(r'$1.23')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('项目数')), findsOneWidget);
    expect(find.descendant(of: overall, matching: find.text('3')), findsOneWidget);
    expect(find.text('项目排行'), findsOneWidget);
    expect(find.text('3 个项目 · 按总 Token 降序 · 点击行设置本机备注'), findsOneWidget);

    final rowA = _key('project-detail-row-$hashA');
    final rowB = _key('project-detail-row-$hashB');
    final rowC = _key('project-detail-row-$hashC');
    expect(rowA, findsOneWidget);
    expect(rowB, findsOneWidget);
    expect(rowC, findsOneWidget);
    // Input order was reversed (c, b, a); the page must sort by total tokens descending.
    expect(tester.getTopLeft(rowA).dy, lessThan(tester.getTopLeft(rowB).dy));
    expect(tester.getTopLeft(rowB).dy, lessThan(tester.getTopLeft(rowC).dy));

    expect(find.descendant(of: rowA, matching: find.text('PRJ · a3f9c1')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('本机备注')), findsNothing);
    expect(find.descendant(of: rowA, matching: find.text('76.8K')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('Claude Code · claude-sonnet-4 · anthropic')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text(r'$0.90')), findsOneWidget);
    for (final chip in <String>['60.0% 占比', 'Cache 命中 64.0%', r'节省 $0.55', '28 次调用', '平均 2.7K / 次', '5 个会话']) {
      expect(find.descendant(of: rowA, matching: find.text(chip)), findsOneWidget, reason: chip);
    }

    expect(find.descendant(of: rowB, matching: find.text('PRJ · b7d2e4')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('32K')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('Codex CLI · gpt-5.2 · openai')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text(r'$0.25')), findsOneWidget);
    for (final chip in <String>['25.0% 占比', 'Cache 命中 50.0%', r'节省 $0.12', '9 次调用', '平均 3.6K / 次', '3 个会话']) {
      expect(find.descendant(of: rowB, matching: find.text(chip)), findsOneWidget, reason: chip);
    }

    expect(find.descendant(of: rowC, matching: find.text('PRJ · c9e0f1')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text('19.2K')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text('Gemini CLI · gemini-2.5-pro · google')), findsOneWidget);
    expect(find.descendant(of: rowC, matching: find.text(r'$0.08')), findsOneWidget);
    for (final chip in <String>['15.0% 占比', 'Cache 命中 40.0%', r'节省 $0.08', '5 次调用', '平均 3.8K / 次', '2 个会话']) {
      expect(find.descendant(of: rowC, matching: find.text(chip)), findsOneWidget, reason: chip);
    }

    expect(find.text('项目仅以加盐 project_hash 的匿名短标签展示，不包含路径、会话明细或设备信息。备注别名仅保存在本机 SharedPreferences，永不上报服务器。'), findsOneWidget);
    // Anonymous hashes never render in full; only the 6-char short label is shown.
    expect(find.textContaining(hashA), findsNothing);
    expect(find.textContaining(hashB), findsNothing);
  });

  testWidgets('Project alias dialog saves, edits, clears and stays local without refetching', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final rowA = _key('project-detail-row-$hashA');
    await tester.tap(rowA);
    await tester.pumpAndSettle();
    expect(_key('project-alias-dialog'), findsOneWidget);
    expect(find.text('设置本机备注'), findsOneWidget);
    expect(find.descendant(of: _key('project-alias-dialog'), matching: find.text('PRJ · a3f9c1')), findsOneWidget);
    expect(find.text('例如：个人博客重构'), findsOneWidget);
    expect(find.text('仅存本机：备注保存在本机 SharedPreferences，不会随任何请求或缓存上报服务器；清除缓存也不会删除备注。'), findsOneWidget);
    expect(_key('project-alias-clear'), findsNothing);
    expect(_key('project-alias-cancel'), findsOneWidget);
    expect(_key('project-alias-save'), findsOneWidget);

    await tester.enterText(_key('project-alias-input'), '  个人博客重构  ');
    await tester.tap(_key('project-alias-save'));
    await tester.pumpAndSettle();
    expect(_key('project-alias-dialog'), findsNothing);
    expect(find.descendant(of: rowA, matching: find.text('个人博客重构')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('本机备注')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('PRJ · a3f9c1')), findsNothing);
    expect(prefs.getString(AppConstants.uiProjectAliasesKey), contains('个人博客重构'));
    expect(repo.projectsCalls, 1, reason: 'saving an alias is local-only and must not refetch');

    // Reopen: the field is prefilled and editing updates the row.
    await tester.tap(rowA);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(_key('project-alias-input')).controller?.text, '个人博客重构');
    expect(_key('project-alias-clear'), findsOneWidget);
    await tester.enterText(_key('project-alias-input'), '内部实验');
    await tester.tap(_key('project-alias-save'));
    await tester.pumpAndSettle();
    expect(find.descendant(of: rowA, matching: find.text('内部实验')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('个人博客重构')), findsNothing);
    expect(prefs.getString(AppConstants.uiProjectAliasesKey), contains('内部实验'));

    // Clear removes the alias and the badge; the anonymous label returns.
    await tester.tap(rowA);
    await tester.pumpAndSettle();
    await tester.tap(_key('project-alias-clear'));
    await tester.pumpAndSettle();
    expect(_key('project-alias-dialog'), findsNothing);
    expect(find.descendant(of: rowA, matching: find.text('PRJ · a3f9c1')), findsOneWidget);
    expect(find.descendant(of: rowA, matching: find.text('本机备注')), findsNothing);
    expect(prefs.getString(AppConstants.uiProjectAliasesKey), isNull);

    // Cancel leaves everything untouched and does not create a local key.
    final rowB = _key('project-detail-row-$hashB');
    await tester.tap(rowB);
    await tester.pumpAndSettle();
    await tester.enterText(_key('project-alias-input'), '不保存');
    await tester.tap(_key('project-alias-cancel'));
    await tester.pumpAndSettle();
    expect(_key('project-alias-dialog'), findsNothing);
    expect(find.descendant(of: rowB, matching: find.text('PRJ · b7d2e4')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('不保存')), findsNothing);
    expect(prefs.getString(AppConstants.uiProjectAliasesKey), isNull);
    expect(repo.projectsCalls, 1);
  });

  testWidgets('ProjectsPage shows the stored local alias on load', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs(<String, Object>{
      AppConstants.uiProjectAliasesKey: '{"$hashB":"副业工具"}',
    });
    final repo = FakeRepository();
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    final rowB = _key('project-detail-row-$hashB');
    expect(find.descendant(of: rowB, matching: find.text('副业工具')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('本机备注')), findsOneWidget);
    expect(find.descendant(of: rowB, matching: find.text('PRJ · b7d2e4')), findsNothing);
    expect(find.descendant(of: _key('project-detail-row-$hashA'), matching: find.text('本机备注')), findsNothing);
  });

  testWidgets('ProjectsPage range selector refetches projects for the chosen range', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    await tester.tap(_key('range-7d'));
    await tester.pumpAndSettle();
    expect(repo.projectsRanges, ['today', '7d']);
    expect(repo.projectsCalls, 2);
    expect(find.text('匿名项目哈希聚合 · 仅存本机别名 · 近 7 天'), findsOneWidget);
  });

  testWidgets('ProjectsPage shows an empty state when there are no projects', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final repo = FakeRepository(projects: _projectsResult(_withProjects(<Map<String, dynamic>>[], totalProjects: 0)));
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('项目排行'), findsOneWidget);
    expect(find.text('0 个项目 · 按总 Token 降序 · 点击行设置本机备注'), findsOneWidget);
    expect(find.text('暂无项目数据'), findsOneWidget);
    expect(find.text('当前时间范围内没有可聚合的项目调用记录'), findsOneWidget);
    expect(_key('projects-list-card'), findsNothing);
  });

  testWidgets('ProjectsPage shows the offline banner for a stale snapshot', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final stale = RepositoryResult<ProjectOverviewResponse>(
      data: results.projects(),
      stale: true,
      fetchedAt: DateTime(2026, 3, 15, 9, 30),
    );
    final repo = FakeRepository(projects: stale);
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('离线模式 · 正在显示本地缓存数据'), findsOneWidget);
    expect(find.textContaining('03-15 09:30'), findsOneWidget);
    expect(_key('project-detail-row-$hashA'), findsOneWidget);
  });

  testWidgets('ProjectsPage shows an error state and retries', (tester) async {
    setPhoneViewport(tester, logicalSize: const Size(390, 1200));
    final prefs = await mockPrefs();
    final repo = FakeRepository();
    repo.projectsError = const ApiException(code: 'internal_error', message: '服务器内部错误', statusCode: 500, kind: ApiErrorKind.http);
    await pumpPage(tester, child: const ProjectsPage(), overrides: testOverrides(prefs: prefs, repository: repo));

    expect(find.text('加载失败'), findsOneWidget);
    expect(find.text('服务器内部错误'), findsOneWidget);
    expect(_key('project-detail-row-$hashA'), findsNothing);

    repo.projectsError = null;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(repo.projectsCalls, 2);
    expect(_key('project-detail-row-$hashA'), findsOneWidget);
  });
}
