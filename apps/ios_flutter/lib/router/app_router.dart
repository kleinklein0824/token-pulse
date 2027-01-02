import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/harnesses/harness_detail_page.dart';
import '../features/harnesses/harnesses_page.dart';
import '../features/models/model_vendor_matrix_page.dart';
import '../features/models/models_page.dart';
import '../features/overview/overview_page.dart';
import '../features/projects/projects_page.dart';
import '../features/settings/budget_editor_page.dart';
import '../features/settings/catalog_editor_page.dart';
import '../features/settings/settings_page.dart';
import '../features/shell/app_shell.dart';

/// App routes: a 4-tab [StatefulShellRoute] plus full-screen detail routes
/// (`/harnesses/:id`, `/models/:canonicalModel`, `/settings/catalog`).
final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(debugLabel: 'root');

String _pathParam(GoRouterState state, String name) {
  final raw = state.pathParameters[name] ?? '';
  if (raw.contains('%')) {
    try {
      return Uri.decodeComponent(raw);
    } catch (_) {
      return raw;
    }
  }
  return raw;
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/overview',
    redirect: (context, state) {
      if (state.uri.path == '/' || state.uri.path.isEmpty) return '/overview';
      return null;
    },
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(navigationShell: navigationShell),
        branches: <StatefulShellBranch>[
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/overview',
                builder: (context, state) => const OverviewPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/harnesses',
                builder: (context, state) => const HarnessesPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/models',
                builder: (context, state) => const ModelsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: <RouteBase>[
              GoRoute(
                path: '/settings',
                builder: (context, state) => const SettingsPage(),
                routes: <RouteBase>[
                  GoRoute(
                    path: 'catalog',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const CatalogEditorPage(),
                  ),
                  GoRoute(
                    path: 'budget',
                    parentNavigatorKey: _rootNavigatorKey,
                    builder: (context, state) => const BudgetEditorPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/harnesses/:id',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => HarnessDetailPage(harnessId: _pathParam(state, 'id')),
      ),
      GoRoute(
        path: '/models/:canonicalModel',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => ModelVendorMatrixPage(canonicalModel: _pathParam(state, 'canonicalModel')),
      ),
      GoRoute(
        path: '/projects',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const ProjectsPage(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
