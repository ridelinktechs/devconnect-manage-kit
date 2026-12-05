import 'package:freezed_annotation/freezed_annotation.dart';

part 'network_entry.freezed.dart';
part 'network_entry.g.dart';

/// Possible values for [NetworkEntry.via] — which interceptor path on
/// the SDK side reported this entry. The raw string also flows through
/// from the SDK payload, so any unknown value is preserved as
/// [NetworkVia.unknown] on the next rebuild.
class NetworkVia {
  const NetworkVia._();

  static const String fetch = 'fetch';
  static const String xhr = 'xhr';
  static const String unknown = 'unknown';

  /// True when [via] should render a visible tag in the UI.
  static bool isKnown(String via) => via == fetch || via == xhr;
}

@freezed
abstract class NetworkEntry with _$NetworkEntry {
  const factory NetworkEntry({
    required String id,
    required String deviceId,
    required String method,
    required String url,
    @Default(0) int statusCode,
    @Default({}) Map<String, String> requestHeaders,
    @Default({}) Map<String, String> responseHeaders,
    dynamic requestBody,
    dynamic responseBody,
    required int startTime,
    int? endTime,
    int? duration,
    String? error,
    @Default(false) bool isComplete,
    @Default('app') String source,
    String? serviceName,
    String? serviceAction,
    @Default(NetworkVia.unknown) String via,

    /// The app's own id for the request; [id] is made unique per row.
    String? requestId,

    /// False when the captured request body isn't the bytes the app sent
    /// (cut, binary, ...): replaying it as shown would send other bytes.
    @Default(true) bool bodyReplayable,

    /// The SDK cut a captured body to its size limit.
    @Default(false) bool bodyTruncated,

    /// The [requestId] of the request this one replays.
    String? replayOf,
  }) = _NetworkEntry;

  factory NetworkEntry.fromJson(Map<String, dynamic> json) =>
      _$NetworkEntryFromJson(json);
}
