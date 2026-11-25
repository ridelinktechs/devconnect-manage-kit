import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../core/replay.dart';
import '../../devconnect_client.dart';

/// Marks a request the Dio or GetX interceptor already reports (its value
/// is the request id), so `DevConnectHttpOverrides` doesn't list it again.
/// It never reaches the server.
const capturedHeader = 'x-devconnect-request-id';

/// A body as the desktop gets it. [exact] when it is the body itself (a
/// replay of it sends the same bytes); [truncated] when it was cut at
/// [DevConnectClient.maxBodyBytes].
typedef ReportedBody = ({Object? body, bool exact, bool truncated});

/// An image up to this size is shown; past it, like other binary, only
/// its size.
const maxShownBinary = 1 << 20;

/// A body on its way through, kept for the report: text up to
/// [DevConnectClient.maxBodyBytes], an image up to [maxShownBinary], an
/// event stream or other binary not at all. With [forReplay] (requests)
/// up to [maxReplayBody] is kept whatever the type. The bytes themselves
/// pass through untouched.
class BodyCapture {
  BodyCapture(this._headers, {this.forReplay = false});

  final HttpHeaders _headers;
  final bool forReplay;
  final _bytes = BytesBuilder(copy: false);
  var _length = 0;

  late final ContentType? _type = _headers.contentType;

  late final int _keep = forReplay
      ? max(maxReplayBody, DevConnectClient.maxBodyBytes) + 1
      : switch (_type) {
          final type? when type.mimeType == 'text/event-stream' => 0,
          final type? when type.primaryType == 'image' => maxShownBinary + 1,
          final type? when _isBinary(type) => 0,
          _ => DevConnectClient.maxBodyBytes + 1,
        };

  void add(List<int> data) {
    final room = _keep - _bytes.length;
    if (room > 0)
      _bytes.add(data.length <= room ? data : data.sublist(0, room));
    _length += data.length;
  }

  /// The whole body, or null when it was too long to keep.
  List<int>? get whole => _bytes.length == _length ? _bytes.toBytes() : null;

  /// The body as JSON or text (cut at [DevConnectClient.maxBodyBytes]), an
  /// image as a `data:` URL, an event stream or other binary as
  /// `<N bytes>`.
  ReportedBody report() {
    if (_length == 0) return (body: null, exact: true, truncated: false);
    final type = _type;
    if (type?.mimeType == 'text/event-stream') {
      return (
        body: '<event stream, $_length bytes>',
        exact: false,
        truncated: false
      );
    }
    final bytes = _bytes.toBytes();
    if (type?.primaryType == 'image') {
      return (
        body: _length <= maxShownBinary
            ? 'data:${type!.mimeType};base64,${base64Encode(bytes)}'
            : '<$_length bytes>',
        exact: false,
        truncated: false,
      );
    }
    if (type != null && _isBinary(type)) {
      return (body: '<$_length bytes>', exact: false, truncated: false);
    }
    // Text, or a body of no stated type: as text when it is UTF-8.
    final limit = DevConnectClient.maxBodyBytes;
    final cut = _length > limit;
    var end = cut ? limit : _length;
    // Cut before a UTF-8 sequence, not inside it.
    while (cut && end > limit - 3 && (bytes[end] & 0xC0) == 0x80) {
      end--;
    }
    try {
      final text = utf8.decode(bytes.sublist(0, end));
      if (cut) return (body: text, exact: false, truncated: true);
      try {
        return (body: jsonDecode(text), exact: true, truncated: false);
      } catch (_) {
        return (body: text, exact: true, truncated: false);
      }
    } on FormatException {
      return (body: '<$_length bytes>', exact: false, truncated: false);
    }
  }

  /// The body as text a breakpoint can show and edit; null when binary.
  String? get text {
    final type = _type;
    if (type != null && (type.primaryType == 'image' || _isBinary(type))) {
      return null;
    }
    try {
      return utf8.decode(_bytes.toBytes());
    } on FormatException {
      return null;
    }
  }
}

/// Whether a body of [type] is binary that's reported by its size alone.
bool _isBinary(ContentType type) =>
    type.mimeType == 'application/octet-stream' ||
    const {'audio', 'video', 'font'}.contains(type.primaryType);

/// [data] the app hands its HTTP client (a map, list, string or bytes) as
/// the desktop gets it: text past [DevConnectClient.maxBodyBytes] is cut.
// shortcut: counts UTF-16 units of text, not bytes; count bytes if a
// non-Latin body ever overflows the desktop.
ReportedBody reportBody(Object? data) {
  if (data == null) return (body: null, exact: true, truncated: false);
  if (data is List<int>) {
    return (body: '<${data.length} bytes>', exact: false, truncated: false);
  }
  String? text;
  try {
    text = data is String ? data : jsonEncode(data);
  } catch (_) {
    return (body: data, exact: false, truncated: false);
  }
  final limit = DevConnectClient.maxBodyBytes;
  if (text.length > limit) {
    return (body: text.substring(0, limit), exact: false, truncated: true);
  }
  if (data is String) {
    try {
      return (body: jsonDecode(data), exact: true, truncated: false);
    } catch (_) {}
  }
  return (body: data, exact: true, truncated: false);
}
