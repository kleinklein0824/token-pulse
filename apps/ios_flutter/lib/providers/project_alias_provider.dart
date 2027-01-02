import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core_providers.dart';

/// In-memory view of the local-only project aliases. Writes persist directly to
/// SharedPreferences via [ProjectAliasStore]; nothing here touches the network.
class ProjectAliasesNotifier extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => ref.read(projectAliasStoreProvider).readAll();

  Future<void> setAlias(String projectHash, String alias) async {
    await ref.read(projectAliasStoreProvider).setAlias(projectHash, alias);
    state = Map<String, String>.unmodifiable(ref.read(projectAliasStoreProvider).readAll());
  }

  Future<void> removeAlias(String projectHash) async {
    await ref.read(projectAliasStoreProvider).removeAlias(projectHash);
    state = Map<String, String>.unmodifiable(ref.read(projectAliasStoreProvider).readAll());
  }
}

final projectAliasesProvider = NotifierProvider<ProjectAliasesNotifier, Map<String, String>>(ProjectAliasesNotifier.new);
