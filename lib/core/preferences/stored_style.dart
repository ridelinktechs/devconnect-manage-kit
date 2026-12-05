import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app_preferences.dart';

/// A page's pick among [count] layouts, kept across launches under [key].
/// A kept pick that no longer names a layout falls back to the first.
abstract class StoredStyle extends Notifier<int> {
  /// Where the pick is kept in the preferences.
  String get key;

  /// How many layouts there are to pick from.
  int get count;

  @override
  int build() {
    final kept = AppPreferences().get<int>(key) ?? 0;
    return kept >= 0 && kept < count ? kept : 0;
  }

  void set(int style) {
    state = style;
    AppPreferences().set(key, style);
  }
}
