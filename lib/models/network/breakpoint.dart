/// Where a breakpoint stops a request: before it is sent, once its
/// response is in, or both.
const breakpointStages = ['request', 'response', 'both'];

/// A breakpoint rule: requests whose [method] (`*` for any) and URL
/// ([urlPattern], found anywhere in it) match pause on the device at
/// [stage]. Saved and sent to devices as [toJson].
class BreakpointRule {
  final String id;
  final bool enabled;
  final String method;
  final String urlPattern;
  final String stage;

  const BreakpointRule({
    required this.id,
    this.enabled = true,
    this.method = '*',
    this.urlPattern = '',
    this.stage = 'request',
  });

  BreakpointRule copyWith({
    bool? enabled,
    String? method,
    String? urlPattern,
    String? stage,
  }) => BreakpointRule(
    id: id,
    enabled: enabled ?? this.enabled,
    method: method ?? this.method,
    urlPattern: urlPattern ?? this.urlPattern,
    stage: stage ?? this.stage,
  );

  /// Why [urlPattern] can't be used, or null when it can.
  String? get patternError => breakpointPatternError(urlPattern);

  Map<String, dynamic> toJson() => {
    'id': id,
    'enabled': enabled,
    'method': method,
    'urlPattern': urlPattern,
    'stage': stage,
  };

  /// A saved rule; null when [json] isn't one.
  static BreakpointRule? tryParse(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    final stage = json['stage'];
    return BreakpointRule(
      id: json['id'] as String,
      enabled: json['enabled'] != false,
      method: json['method'] is String ? json['method'] as String : '*',
      urlPattern: json['urlPattern'] is String
          ? json['urlPattern'] as String
          : '',
      stage: breakpointStages.contains(stage) ? stage as String : 'request',
    );
  }
}

/// Why [pattern] can't be a rule's URL pattern, or null when it can: the
/// regex parser's message, or '' when [pattern] is blank.
String? breakpointPatternError(String pattern) {
  if (pattern.trim().isEmpty) return '';
  try {
    RegExp(pattern);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}

/// A request a device holds at a breakpoint until the desktop resumes it
/// or the device's timeout passes.
class BreakpointHit {
  final String hitId;
  final String deviceId;
  final String ruleId;

  /// `request` (not sent yet) or `response` (its answer is in).
  final String stage;
  final String requestId;

  /// `{method, url, headers, body}` as the app is about to send them.
  final Map<String, dynamic> request;

  /// `{status, headers, body}` at the response stage.
  final Map<String, dynamic>? response;

  /// When the desktop got the hit, in ms since the epoch.
  final int receivedAt;

  const BreakpointHit({
    required this.hitId,
    required this.deviceId,
    required this.ruleId,
    required this.stage,
    required this.requestId,
    required this.request,
    required this.receivedAt,
    this.response,
  });

  /// A `client:breakpoint:hit` payload (plus `deviceId`); null when it has
  /// no `hitId`. Fields of the wrong type are read as absent.
  static BreakpointHit? fromPayload(
    Map<String, dynamic> p, {
    required int now,
  }) {
    final hitId = p['hitId'];
    if (hitId is! String || hitId.isEmpty) return null;
    Map<String, dynamic>? map(Object? v) =>
        v is Map ? v.cast<String, dynamic>() : null;
    String text(Object? v) => v is String ? v : '';
    final response = map(p['response']);
    return BreakpointHit(
      hitId: hitId,
      deviceId: text(p['deviceId']),
      ruleId: text(p['ruleId']),
      stage:
          p['stage'] == 'response' || (p['stage'] == null && response != null)
          ? 'response'
          : 'request',
      requestId: text(p['requestId']),
      request: map(p['request']) ?? const {},
      response: response,
      receivedAt: now,
    );
  }

  String get method => '${request['method'] ?? 'GET'}'.toUpperCase();
  String get url => '${request['url'] ?? ''}';
}
