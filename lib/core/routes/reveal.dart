import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../server/providers/server_providers.dart';
import 'page_hooks.dart';

/// Shows entry [id], sent by [deviceId], on the page at [path]: picks its
/// device when another one is picked (All devices when it's gone), opens
/// the page and asks it to select the entry ([revealProvider]).
void revealEntry(
  BuildContext context,
  WidgetRef ref, {
  required String path,
  required String id,
  required String deviceId,
}) {
  final picked = ref.read(selectedDeviceProvider);
  if (picked != allDevicesValue && picked != deviceId) {
    final connected = ref
        .read(connectedDevicesProvider)
        .any((d) => d.deviceId == deviceId);
    ref
        .read(selectedDeviceProvider.notifier)
        .select(connected ? deviceId : allDevicesValue);
  }
  ref.read(revealProvider.notifier).show(path, id);
  GoRouter.of(context).go(path);
}

/// Of [entries] (oldest first) that [fromDevice] keeps, the latest one at
/// or before time [at], the last to arrive on a tie; else the first one
/// after it; null when none is kept.
T? nearestAtOrBefore<T>(
  Iterable<T> entries,
  int at, {
  required bool Function(T) fromDevice,
  required int Function(T) timeOf,
}) {
  T? before;
  T? after;
  int? beforeTime;
  int? afterTime;
  for (final e in entries) {
    if (!fromDevice(e)) continue;
    final t = timeOf(e);
    if (t <= at) {
      if (beforeTime == null || t >= beforeTime) {
        before = e;
        beforeTime = t;
      }
    } else if (afterTime == null || t < afterTime) {
      after = e;
      afterTime = t;
    }
  }
  return before ?? after;
}
