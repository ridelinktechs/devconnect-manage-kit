part of '../ws_message_handler.dart';

extension _NetworkMessages on WsMessageHandler {
  /// The row id of one logical request: its start and complete share it,
  /// and no two requests get the same one, even when an app reuses a
  /// `requestId` (React Native reuses XHR objects) or two devices pick
  /// the same one. Same-id requests still open pair up oldest first.
  String _uniqueNetworkId(DCMessage message, Map<String, dynamic> payload) {
    final raw = _string(payload['requestId']);
    final base = raw != null && raw.isNotEmpty ? raw : message.id;
    final trip = '${message.deviceId}|$base';
    String issue() =>
        _openTrips.containsKey(base) || _closedTrips.containsKey(base)
        ? _disambiguate(base)
        : base;
    if (message.type != WsMessageTypes.clientNetworkRequestComplete) {
      final id = issue();
      _openTrips[id] = trip;
      _trimTrips(_openTrips, 2048);
      return id;
    }
    final open = _openTrips.entries
        .where((e) => e.value == trip)
        .firstOrNull
        ?.key;
    if (open != null) {
      _openTrips.remove(open);
      _closedTrips[open] = trip;
      _trimTrips(_closedTrips, 20000);
      return open;
    }
    // A repeated complete joins its request's row.
    final closed = _closedTrips.entries
        .where((e) => e.value == trip)
        .lastOrNull
        ?.key;
    if (closed != null) return closed;
    final id = issue();
    _closedTrips[id] = trip;
    _trimTrips(_closedTrips, 20000);
    return id;
  }

  String _disambiguate(String base) {
    final seq = (++_networkSeq).toRadixString(36);
    final micros = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _uuid.v4().substring(0, 4);
    return '$base-$micros-$seq-$rand';
  }

  /// Forgets the older half of [trips] once it holds more than [max];
  /// finished ones are kept for more rows than a list holds (10K).
  void _trimTrips(Map<String, String> trips, int max) {
    if (trips.length <= max) return;
    trips.keys.take(trips.length - max ~/ 2).toList().forEach(trips.remove);
  }

  void _handleNetwork(DCMessage message) {
    final p = message.payload;
    final reqHeaders = _castStringMap(p['requestHeaders']);
    final resHeaders = _castStringMap(p['responseHeaders']);
    final reqBody = p['requestBody'];
    final resBody = p['responseBody'];
    final url = normalizeNetworkUrl(_string(p['url']));
    final detected = detectService(
      url,
      headers: {...reqHeaders, ...resHeaders},
      body: reqBody,
    );
    final requestId = _string(p['requestId']);
    final entry = NetworkEntry(
      id: _uniqueNetworkId(message, p),
      requestId: requestId != null && requestId.isNotEmpty ? requestId : null,
      bodyReplayable: p['bodyReplayable'] != false,
      bodyTruncated: p['bodyTruncated'] == true,
      replayOf: _string(p['replayOf']),
      deviceId: message.deviceId,
      method: _string(p['method']) ?? 'GET',
      url: url,
      statusCode: _int(p['statusCode']) ?? 0,
      requestHeaders: reqHeaders,
      responseHeaders: resHeaders,
      requestBody: reqBody,
      responseBody: resBody,
      startTime: _int(p['startTime']) ?? message.timestamp,
      endTime: _int(p['endTime']),
      duration: _int(p['duration']),
      error: _text(p['error']),
      isComplete: message.type == WsMessageTypes.clientNetworkRequestComplete,
      source: _string(p['source']) ?? 'app',
      serviceName: detected?.name,
      serviceAction: detected?.action,
      via: _string(p['via']) ?? NetworkVia.unknown,
    );
    _networkController.add(entry);
  }

  /// Coerce a JSON-decoded map (keys/values are `dynamic`) into a flat
  /// `Map<String, String>`. Header values from RN SDKs are sometimes
  /// objects or arrays (e.g. `map: { apiKey: 'xxx' }`); calling `.toString()`
  /// on those would yield `[object Object]` (JS-style) or a noisy
  /// `{key: value}` rendering (Dart-style). JSON-encode nested types so
  /// the UI can render them as inspectable JSON. Primitives pass through
  /// unchanged — no quotes around `42` or `true`.
  Map<String, String> _castStringMap(dynamic map) {
    if (map is! Map) return {};
    return map.map((k, v) => MapEntry(k.toString(), _stringifyHeaderValue(v)));
  }

  /// Render a single header value as a string the UI can show. Handles
  /// three layers of defense so an object/array header survives intact
  /// end-to-end:
  ///   1. Real `Map`/`List` Dart values → pretty-print JSON (the SDK
  ///      sent a structured value, e.g. `map: { apiKey: 'x' }`).
  ///   2. Strings that look like JSON (start with `{`/`[`, end with
  ///      `}`/`]`) → try to parse and pretty-print. This catches the
  ///      case where the SDK pre-stringified via `JSON.stringify` before
  ///      sending over WS.
  ///   3. Strings that are unrecoverable (e.g. the literal
  ///      `[object Object]` from JS's `String(obj)`) → label them as
  ///      `<unrecoverable object>` so the user knows the original shape
  ///      is gone, but at least they don't see a useless placeholder.
  String _stringifyHeaderValue(dynamic v) {
    if (v == null) return '';
    if (v is String) return _decodeMaybeJsonString(v);
    if (v is num || v is bool) return v.toString();
    if (v is List || v is Map) {
      try {
        return const JsonEncoder.withIndent('  ').convert(v);
      } catch (_) {
        try {
          return jsonEncode(v);
        } catch (_) {
          return v.toString();
        }
      }
    }
    return v.toString();
  }

  /// If [s] looks like a JSON document (object or array), try to parse
  /// and pretty-print it. Otherwise return [s] verbatim. Strings that
  /// are unrecoverable object literals (`[object Object]`) get labeled
  /// so the user knows the original value was lost upstream.
  String _decodeMaybeJsonString(String s) {
    final t = s.trim();
    final looksLikeObject = t.startsWith('{') && t.endsWith('}');
    final looksLikeArray = t.startsWith('[') && t.endsWith(']');
    if (looksLikeObject || looksLikeArray) {
      try {
        final decoded = jsonDecode(t);
        if (decoded is Map || decoded is List) {
          return const JsonEncoder.withIndent('  ').convert(decoded);
        }
      } catch (_) {}
    }
    // JS's String(obj) on a plain object produces the literal
    // "[object Object]". There's no way to recover the original, so
    // label it clearly so the user knows the SDK stripped the value.
    if (s == '[object Object]') return '<unrecoverable object>';
    return s;
  }
}
