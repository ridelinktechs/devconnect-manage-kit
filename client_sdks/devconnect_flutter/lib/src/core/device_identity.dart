import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:uuid/uuid.dart';

import 'native_bridge.dart';

/// What the handshake says about this device: an id that stays the same
/// across launches and differs between two simulators or emulators, the
/// device's real name, and its OS version.
Future<({String id, String name, String osVersion})> deviceIdentity(
    String appName) async {
  String uuid(String seed) => const Uuid().v5(Namespace.url.value, seed);
  try {
    final info = DeviceInfoPlugin();
    if (Platform.isAndroid) {
      final android = await info.androidInfo;
      final androidId = await nativeDeviceId();
      return (
        id: uuid(androidId ?? '${android.fingerprint}:$appName'),
        name: android.model,
        osVersion: 'Android ${android.version.release}',
      );
    }
    if (Platform.isIOS) {
      final ios = await info.iosInfo;
      return (
        id: ios.identifierForVendor ?? uuid('$appName:${ios.name}'),
        // From iOS 16 a device's name is just "iPhone" without an
        // entitlement; a simulator's is its own ("iPhone 16 Pro").
        name: ios.name == ios.model ? ios.modelName : ios.name,
        osVersion: '${ios.systemName} ${ios.systemVersion}',
      );
    }
    if (Platform.isMacOS) {
      final mac = await info.macOsInfo;
      return (
        id: uuid('${mac.systemGUID ?? mac.computerName}:$appName'),
        name: mac.computerName,
        osVersion:
            'macOS ${mac.majorVersion}.${mac.minorVersion}.${mac.patchVersion}',
      );
    }
  } catch (_) {}
  return (
    id: uuid('$appName:${Platform.localHostname}:${Platform.operatingSystem}'),
    name: Platform.localHostname,
    osVersion: Platform.operatingSystemVersion,
  );
}
