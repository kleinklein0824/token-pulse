import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import '../core/theme/liuli_style.dart';
import 'core_providers.dart';

/// Persists the selected glazed-light (琉璃光) effect style in
/// SharedPreferences under [AppConstants.uiLiuliKey].
class LiuliStyleController extends Notifier<LiuliEffectStyle> {
  @override
  LiuliEffectStyle build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    return LiuliEffectStyleX.fromId(prefs.getString(AppConstants.uiLiuliKey));
  }

  Future<void> select(LiuliEffectStyle style) async {
    if (style == state) return;
    state = style;
    await ref
        .read(sharedPreferencesProvider)
        .setString(AppConstants.uiLiuliKey, style.storageId);
  }
}

final liuliStyleProvider =
    NotifierProvider<LiuliStyleController, LiuliEffectStyle>(
      LiuliStyleController.new,
    );

/// Incremented to replay the current effect as a full-screen preview over the
/// shell (used by the "琉璃光效" settings card and its preview button).
class LiuliPreviewController extends Notifier<int> {
  @override
  int build() => 0;

  void play() => state = state + 1;
}

final liuliPreviewTickProvider = NotifierProvider<LiuliPreviewController, int>(
  LiuliPreviewController.new,
);
