import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants/app_constants.dart';
import 'core_providers.dart';

/// Global range preset (`today` / `7d` / `30d`) persisted in SharedPreferences.
class RangeNotifier extends Notifier<String> {
  @override
  String build() {
    final prefs = ref.watch(sharedPreferencesProvider);
    final stored = prefs.getString(AppConstants.uiRangeKey);
    if (stored != null && AppConstants.selectableRanges.contains(stored)) return stored;
    return AppConstants.defaultRange;
  }

  Future<void> setRange(String range) async {
    if (!AppConstants.selectableRanges.contains(range) || range == state) return;
    state = range;
    await ref.read(sharedPreferencesProvider).setString(AppConstants.uiRangeKey, range);
  }
}

final rangeProvider = NotifierProvider<RangeNotifier, String>(RangeNotifier.new);

/// Optional query filters applied to summary / matrix / heatmap requests.
@immutable
class Filters {
  const Filters({this.harness, this.model, this.vendor, this.device});

  final String? harness;
  final String? model;
  final String? vendor;
  final String? device;

  bool get isEmpty => harness == null && model == null && vendor == null && device == null;

  bool get isNotEmpty => !isEmpty;

  Filters copyWith({String? harness, String? model, String? vendor, String? device}) => Filters(
        harness: harness ?? this.harness,
        model: model ?? this.model,
        vendor: vendor ?? this.vendor,
        device: device ?? this.device,
      );

  @override
  bool operator ==(Object other) =>
      other is Filters && other.harness == harness && other.model == model && other.vendor == vendor && other.device == device;

  @override
  int get hashCode => Object.hash(harness, model, vendor, device);
}

class FiltersNotifier extends Notifier<Filters> {
  @override
  Filters build() => const Filters();

  void setHarness(String? value) => state = Filters(harness: value, model: state.model, vendor: state.vendor, device: state.device);
  void setModel(String? value) => state = Filters(harness: state.harness, model: value, vendor: state.vendor, device: state.device);
  void setVendor(String? value) => state = Filters(harness: state.harness, model: state.model, vendor: value, device: state.device);
  void setDevice(String? value) => state = Filters(harness: state.harness, model: state.model, vendor: state.vendor, device: value);
  void clear() => state = const Filters();
}

final filtersProvider = NotifierProvider<FiltersNotifier, Filters>(FiltersNotifier.new);

/// Whether the usage island overlay is expanded. Lifted into a provider so
/// the Windows tray menu can open the usage island directly.
class UsageIslandOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void setOpen(bool open) {
    if (state != open) state = open;
  }

  void open() => setOpen(true);
  void close() => setOpen(false);
}

final usageIslandOpenProvider = NotifierProvider<UsageIslandOpenNotifier, bool>(UsageIslandOpenNotifier.new);
