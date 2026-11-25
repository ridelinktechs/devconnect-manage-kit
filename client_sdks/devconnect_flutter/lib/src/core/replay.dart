import 'dart:collection';
import 'dart:convert';

import '../interceptors/network/http_client_interceptor.dart';

/// A request body longer than this isn't kept for replays.
const maxReplayBody = 1 << 20;

/// A request as the app sent it. [body] is null when it was too long to
/// keep.
typedef _RawRequest = ({
  String method,
  String url,
  Map<String, String> headers,
  List<int>? body,
});

final _raw = LinkedHashMap<String, _RawRequest>();
var _rawBytes = 0;

/// Keeps the last 100 requests as sent, headers unredacted, for
/// `server:network:replay`. A [body] over [maxReplayBody] (or null) is
/// remembered as unavailable.
void rememberRequest(String requestId, String method, String url,
    Map<String, String> headers, List<int>? body) {
  _forget(requestId);
  final kept = body != null && body.length <= maxReplayBody ? body : null;
  _raw[requestId] = (method: method, url: url, headers: headers, body: kept);
  _rawBytes += kept?.length ?? 0;
  while (_raw.length > 100 || _rawBytes > 16 << 20) {
    _forget(_raw.keys.first);
  }
}

void _forget(String requestId) =>
    _rawBytes -= _raw.remove(requestId)?.body?.length ?? 0;

/// Sends a captured request again: as the app sent it, or exactly as
/// [p] has it when `edited`. Null once sent, else why it wasn't
/// (`body_unavailable` when only the shown, inexact body is known).
Future<String?> replayRequest(Map<String, dynamic> p) async {
  final requestId = '${p['requestId'] ?? ''}';
  final raw = _raw[requestId];
  final edited = p['edited'] == true;
  if (!edited && raw != null) {
    final body = raw.body;
    if (body == null) return 'body_unavailable';
    return _send(raw.method, raw.url, raw.headers, body, requestId);
  }
  if (!edited && p['bodyReplayable'] == false) return 'body_unavailable';
  final body = p['body'];
  return _send(
    '${p['method'] ?? 'GET'}',
    '${p['url'] ?? ''}',
    {
      for (final MapEntry(:key, :value) in (p['headers'] as Map? ?? {}).entries)
        '$key': '$value',
    },
    body == null
        ? const []
        : utf8.encode(body is String ? body : jsonEncode(body)),
    requestId,
  );
}

const _hopHeaders = {'host', 'content-length', 'transfer-encoding'};

Future<String?> _send(String method, String url, Map<String, String> headers,
    List<int> body, String replayOf) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !uri.hasScheme) return 'error: invalid url "$url"';
  final client = replayHttpClient(replayOf);
  try {
    final request = await client.openUrl(method.toUpperCase(), uri);
    headers.forEach((name, value) {
      if (!_hopHeaders.contains(name.toLowerCase())) {
        request.headers.set(name, value);
      }
    });
    if (body.isNotEmpty) {
      request.contentLength = body.length;
      request.add(body);
    }
    await (await request.close()).drain<void>();
  } catch (_) {
    // Reported like any other failed request.
  } finally {
    client.close();
  }
  return null;
}
