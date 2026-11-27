part of '../ws_message_handler.dart';

extension _LogMessages on WsMessageHandler {
  void _handleLog(DCMessage message) {
    final p = message.payload;
    final entry = LogEntry(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      level: _parseLogLevel(_string(p['level']) ?? 'info'),
      message: _text(p['message']) ?? '',
      timestamp: message.timestamp,
      metadata: _object(p['metadata']),
      stackTrace: _text(p['stackTrace']),
      tag: _text(p['tag']),
    );
    _logController.add(entry);
  }

  LogLevel _parseLogLevel(String level) {
    switch (level.toLowerCase()) {
      case 'debug':
        return LogLevel.debug;
      case 'warn':
      case 'warning':
        return LogLevel.warn;
      case 'error':
        return LogLevel.error;
      default:
        return LogLevel.info;
    }
  }

  void _handleError(DCMessage message) {
    final p = message.payload;
    final metadata = switch (p['metadata']) {
      final Map m => m.cast<String, dynamic>(),
      final String s when s.isNotEmpty => {'metadata': s},
      _ => null,
    };
    final runtime = _string(p['runtime']);
    // A crash is reported on the next launch: date it when it happened.
    final crashedAt =
        _int(metadata?['crashedAt']) ??
        (message.type == WsMessageTypes.clientCrash
            ? _int(metadata?['timestamp'])
            : null);
    final entry = ErrorEvent(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      platform: _parseErrorPlatform(_string(p['platform']) ?? 'js'),
      severity: _parseErrorSeverity(_string(p['severity']) ?? 'error'),
      message: _text(p['message']) ?? '',
      timestamp: crashedAt ?? message.timestamp,
      stackTrace: _text(p['stackTrace']),
      source: _text(p['source']),
      deviceInfo: _text(p['deviceInfo']),
      metadata: runtime == null ? metadata : {...?metadata, 'runtime': runtime},
      mapId: _string(p['mapId']),
      bundleName: _string(p['bundleName']),
      buildId: _string(p['buildId']),
    );
    _errorController.add(entry);
  }

  /// Keeps a source map an app uploaded (RN release builds) to symbolicate
  /// its errors with. The map stays as sent — a JSON object, JSON text or
  /// base64 of it — and is decoded once, off the UI isolate, when first
  /// needed (see `symbolicate`). A re-upload only records the device.
  void _handleSourceMap(DCMessage message) {
    final p = message.payload;
    final mapId = _string(p['mapId']);
    final map = p['map'];
    if (mapId == null || mapId.isEmpty || map == null) return;
    if (_sourceMaps[mapId] case final known?) {
      known.devices.add(message.deviceId);
      return;
    }
    _sourceMaps[mapId] = (
      devices: {message.deviceId},
      bundleName: _string(p['bundleName']),
      buildId: _string(p['buildId']),
      map: map,
    );
    _trimSourceMaps();
  }

  /// The maps that may symbolicate [error], best first: the one it names,
  /// else those its device uploaded for its bundle and build, newest first.
  List<({String id, Object map})> _sourceMapsFor(ErrorEvent error) {
    if (_sourceMaps[error.mapId] case final named?) {
      return [(id: error.mapId!, map: named.map)];
    }
    bool fits(String? want, String? has) =>
        want == null || has == null || want == has;
    return [
      for (final MapEntry(key: id, value: m)
          in _sourceMaps.entries.toList().reversed)
        if (m.devices.contains(error.deviceId) &&
            fits(error.bundleName, m.bundleName) &&
            fits(error.buildId, m.buildId))
          (id: id, map: m.map),
    ];
  }

  void _trimSourceMaps() {
    if (_sourceMaps.length <= 32) return;
    final drop = _sourceMaps.length - 16;
    final keys = _sourceMaps.keys.toList(growable: false);
    for (var i = 0; i < drop; i++) {
      _sourceMaps.remove(keys[i]);
    }
  }

  ErrorPlatform _parseErrorPlatform(String platform) {
    switch (platform.toLowerCase()) {
      case 'android':
        return ErrorPlatform.android;
      case 'ios':
        return ErrorPlatform.ios;
      case 'native':
        return ErrorPlatform.native;
      default:
        return ErrorPlatform.js;
    }
  }

  ErrorSeverity _parseErrorSeverity(String severity) {
    switch (severity.toLowerCase()) {
      case 'fatal':
        return ErrorSeverity.fatal;
      case 'crash':
        return ErrorSeverity.crash;
      case 'warning':
        return ErrorSeverity.warning;
      case 'info':
        return ErrorSeverity.info;
      default:
        return ErrorSeverity.error;
    }
  }
}
