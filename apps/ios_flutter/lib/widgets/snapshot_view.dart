import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/errors/api_exception.dart';
import '../data/repository.dart';
import 'state_views.dart';

/// Renders an [AsyncValue] of a cached repository result: data (fresh or
/// stale), a configuration hint, an error with retry, or a loading skeleton.
class SnapshotView<T> extends StatelessWidget {
  const SnapshotView({super.key, required this.value, required this.builder, required this.onRetry, this.skeleton, this.errorTitle});

  final AsyncValue<RepositoryResult<T>> value;
  final Widget Function(BuildContext context, RepositoryResult<T> result) builder;
  final Future<void> Function() onRetry;
  final Widget? skeleton;
  final String? errorTitle;

  @override
  Widget build(BuildContext context) {
    final result = value.value;
    if (result != null) return builder(context, result);
    if (value.hasError) {
      final api = asApiException(value.error);
      if (api.kind == ApiErrorKind.configuration) {
        return ConfigurationNeededView(message: api.userMessage, onOpenSettings: () => context.go('/settings'));
      }
      return ErrorState(title: errorTitle ?? '加载失败', message: api.userMessage, onRetry: onRetry);
    }
    return skeleton ?? const SkeletonList();
  }
}
