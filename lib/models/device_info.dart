import 'package:freezed_annotation/freezed_annotation.dart';

part 'device_info.freezed.dart';
part 'device_info.g.dart';

@freezed
abstract class DeviceInfo with _$DeviceInfo {
  const factory DeviceInfo({
    required String deviceId,
    required String deviceName,
    required String platform,
    required String osVersion,
    required String appName,
    required String appVersion,
    String? versionCode,
    String? sdkVersion,
    DateTime? connectedAt,
    String? clientIp,

    /// 'loopback' | 'pairing' | 'none' as the SDK reported it; null for
    /// SDKs older than protocol v2.
    String? trust,

    /// Protocol features the SDK implements (`heartbeat`, `chunk`, ...).
    @Default([]) List<String> capabilities,
  }) = _DeviceInfo;

  factory DeviceInfo.fromJson(Map<String, dynamic> json) =>
      _$DeviceInfoFromJson(json);
}
