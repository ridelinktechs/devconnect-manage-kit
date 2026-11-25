part of '../devconnect_client.dart';

/// A message longer than this goes out in `client:chunk` pieces of this
/// size, one at a time, when the desktop takes them.
const _chunkSize = 256 * 1024;

const _maxQueued = 1000;
const _maxQueuedBytes = 5 * 1024 * 1024;
const _ids = Uuid();

Map<String, dynamic> _envelope(String type, Map<String, dynamic> payload,
        [String? correlationId]) =>
    {
      'id': _ids.v4(),
      'type': type,
      'timestamp': DateTime.now().millisecondsSinceEpoch,
      'payload': payload,
      if (correlationId != null) 'correlationId': correlationId,
    };

/// [message] as JSON. A payload jsonEncode rejects is made encodable in
/// place, so that is done once; null when even that fails.
String? _encode(Map<String, dynamic> message) {
  try {
    return jsonEncode(message);
  } catch (_) {
    message['payload'] = DevConnectClient.sanitizeForJson(message['payload']);
    try {
      return jsonEncode(message);
    } catch (_) {
      return null;
    }
  }
}

/// Keeps [message] until a session takes it.
void _enqueue(Map<String, dynamic> message) {
  DevConnectClient._queue.add(message);
  _trimQueue();
}

/// Drops the oldest messages past 1000 or 5 MB.
void _trimQueue() {
  final queue = DevConnectClient._queue;
  var bytes = 0;
  for (final message in queue) {
    bytes += (message['size'] ??= _encode(message)?.length ?? 0) as int;
  }
  while (queue.isNotEmpty &&
      (queue.length > _maxQueued || bytes > _maxQueuedBytes)) {
    bytes -= queue.removeAt(0)['size'] as int;
  }
}

/// Whether the platform says the app is in the background.
bool get _inBackground {
  try {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden;
  } catch (_) {
    return false;
  }
}

extension _Connection on DevConnectClient {
  /// One connection attempt; when it fails, or its socket goes, the next
  /// one is scheduled.
  Future<void> _connect() async {
    if (_connecting || _socket != null || _closedByUser) return;
    _connecting = true;
    _reconnectTimer?.cancel();
    try {
      final host = await _pickHost();
      if (host == null || _closedByUser) {
        _scheduleReconnect();
        return;
      }
      _host = host;
      // shortcut: a socket that connects after the timeout is left open.
      final socket = await WebSocket.connect('ws://$host:$_port',
              customClient: wsHttpClient)
          .timeout(const Duration(seconds: 5));
      if (_closedByUser) {
        unawaited(socket.close());
        return;
      }
      _socket = socket;
      _trust = DevConnectClient.isLoopback(host)
          ? 'loopback'
          : _pairingCode != null
              ? 'pairing'
              : 'none';
      _lastReceived = DateTime.now();
      _subscription = socket.listen(
        (data) => _onFrame(socket, data),
        onDone: () => _onSocketGone(socket),
        onError: (_) => _onSocketGone(socket),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect();
    } finally {
      _connecting = false;
    }
  }

  /// An explicit host, always. Otherwise the last good host, with a full
  /// discovery at most once a minute and never in the background.
  Future<String?> _pickHost() async {
    if (_fixedHost) return _host;
    final last = _lastDiscovery;
    if (_inBackground ||
        (last != null &&
            DateTime.now().difference(last) < const Duration(minutes: 1))) {
      return _lastGoodHost;
    }
    _lastDiscovery = DateTime.now();
    final found = await autoDetectHost(_port,
        isRejected: (host, machineId) =>
            DevConnectClient._rejected.contains('$host|$machineId'));
    return found ?? _lastGoodHost;
  }

  void _scheduleReconnect() {
    if (_closedByUser) return;
    _reconnectTimer?.cancel();
    _reconnectTimer =
        Timer(reconnectDelay(_attempt++), () => unawaited(_connect()));
  }

  void _onFrame(WebSocket socket, Object? data) {
    if (socket != _socket) return;
    _lastReceived = DateTime.now();
    try {
      final message = jsonDecode(data as String);
      if (message is Map<String, dynamic>) _onMessage(message);
    } catch (_) {}
  }

  void _onSocketGone(WebSocket socket) {
    if (socket != _socket) return;
    final wasReady = _ready;
    unawaited(_drop());
    if (wasReady) {
      try {
        onDisconnected?.call();
      } catch (_) {}
    }
    _scheduleReconnect();
  }

  /// Ends the current socket's session. What it didn't send yet waits for
  /// the next one; requests held at a breakpoint go on.
  Future<void> _drop() async {
    final socket = _socket;
    _socket = null;
    _ready = _trusted = false;
    _nonce = null;
    _watchdog?.cancel();
    _chunkTimer?.cancel();
    _chunkTimer = null;
    _bigSent = 0;
    if (_big.isNotEmpty) {
      DevConnectClient._queue.insertAll(0, [for (final big in _big) big.$1]);
      _big.clear();
      _trimQueue();
    }
    releaseBreakpoints();
    unawaited(_subscription?.cancel());
    _subscription = null;
    try {
      await socket?.close();
    } catch (_) {}
  }

  void _onHello(Map<String, dynamic> p) {
    if (_nonce != null) return;
    _machineId = p['machineId'] is String ? p['machineId'] as String : null;
    _serverCapabilities = {
      for (final c
          in p['capabilities'] is List ? p['capabilities'] as List : const [])
        '$c',
    };
    _heartbeatMs =
        p['heartbeatMs'] is num ? (p['heartbeatMs'] as num).toInt() : null;
    _startWatchdog();
    if (DevConnectClient._rejected.contains('$_host|$_machineId')) {
      unawaited(_drop());
      _scheduleReconnect();
      return;
    }
    final nonce = _nonce = newNonce();
    _transmit(_envelope('client:handshake', {
      'deviceInfo': {
        'deviceId': _deviceId,
        'deviceName': _deviceName,
        'platform': _platform,
        'osVersion': _osVersion,
        'appName': _appName,
        'appVersion': _appVersion,
        if (_versionCode != null) 'versionCode': _versionCode,
        'sdkVersion': devConnectSdkVersion,
      },
      'nonce': nonce,
      'capabilities': clientCapabilities,
      'trust': _trust,
    }));
    // With a pairing code nothing goes out before the desktop's proof.
    if (_pairingCode == null) _startSession();
  }

  void _onAck(Map<String, dynamic> p) {
    final nonce = _nonce;
    final machineId = _machineId;
    final code = _pairingCode;
    if (nonce == null || (code != null && _ready)) return;
    if (code != null) {
      final proof = p['pairingProof'];
      if (proof is! String ||
          machineId == null ||
          !proofMatches(proof, pairingProof(code, nonce, machineId))) {
        _rejectHost();
        return;
      }
    }
    if (p['deviceId'] case final String id) _effectiveDeviceId = id;
    if (p['heartbeatMs'] case final num ms) _heartbeatMs = ms.toInt();
    _startWatchdog();
    _attempt = 0;
    _lastGoodHost = _host;
    if (machineId != null) unawaited(saveHostCache(_host, _port, machineId));
    if (code != null) _startSession();
    try {
      onConnected?.call();
    } catch (_) {}
  }

  /// The desktop didn't prove it knows the pairing code: never again in
  /// this process.
  void _rejectHost() {
    if (DevConnectClient._rejected.add('$_host|$_machineId')) {
      Zone.root.print('DevConnect: $_host failed the pairing check');
    }
    if (_lastGoodHost == _host) _lastGoodHost = null;
    unawaited(_drop());
    _scheduleReconnect();
  }

  /// The desktop may get events now: the commands, then what waited.
  void _startSession() {
    _ready = true;
    _trusted = _trust == 'loopback' || _pairingCode != null;
    _announceCommands();
    final waiting = List.of(DevConnectClient._queue);
    DevConnectClient._queue.clear();
    waiting.forEach(_transmit);
  }

  /// A desktop that set a heartbeat and has been silent for three of them
  /// is gone.
  void _startWatchdog() {
    _watchdog?.cancel();
    final ms = _heartbeatMs;
    final socket = _socket;
    if (ms == null || ms <= 0 || socket == null) return;
    _watchdog = Timer.periodic(Duration(milliseconds: ms), (_) {
      if (DateTime.now().difference(_lastReceived).inMilliseconds > 3 * ms) {
        _onSocketGone(socket);
      }
    });
  }

  /// Sends [message] on the current socket: credentials redacted when the
  /// session isn't trusted, in chunks when it is long.
  void _transmit(Map<String, dynamic> message) {
    final socket = _socket;
    if (socket == null) return _enqueue(message);
    message.remove('size');
    message['deviceId'] = _deviceId;
    if (!_trusted &&
        '${message['type']}'.startsWith('client:network:') &&
        message['payload'] is Map<String, dynamic>) {
      message['payload'] =
          redactHeaders(message['payload'] as Map<String, dynamic>);
    }
    final json = _encode(message);
    if (json == null) return;
    if (json.length > _chunkSize && _serverCapabilities.contains('chunk')) {
      _big.add((message, json));
      _sendChunk();
      return;
    }
    try {
      socket.add(json);
    } catch (_) {
      _enqueue(message);
    }
  }

  /// Sends the next piece of the first long message, unless one still
  /// waits for its `server:chunk_ack`.
  void _sendChunk() {
    final socket = _socket;
    if (_chunkTimer != null || _big.isEmpty || socket == null) return;
    final json = _big.first.$2;
    if (_bigSent == 0) _bigId = _ids.v4();
    var end = min(_bigSent + _chunkSize, json.length);
    // A surrogate pair stays in one piece.
    if (end < json.length && (json.codeUnitAt(end - 1) & 0xFC00) == 0xD800) {
      end--;
    }
    final data = json.substring(_bigSent, end);
    _bigSent = end;
    _chunkTimer =
        Timer(const Duration(seconds: 15), () => _chunkAcked(timedOut: true));
    try {
      socket.add(jsonEncode({
        'type': 'client:chunk',
        'payload': {'id': _bigId, 'data': data, 'last': end == json.length},
      }));
    } catch (_) {}
  }

  /// The piece in flight was acked, or not in time, which gives up the rest
  /// of its message.
  void _chunkAcked({bool timedOut = false}) {
    _chunkTimer?.cancel();
    _chunkTimer = null;
    if (_big.isEmpty) return;
    if (timedOut || _bigSent >= _big.first.$2.length) {
      _big.removeAt(0);
      _bigSent = 0;
    }
    _sendChunk();
  }
}
