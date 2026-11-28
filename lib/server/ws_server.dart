import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/constants/ws_constants.dart';
import '../core/preferences/app_preferences.dart';
import '../models/device_info.dart';
import 'protocol/dc_message.dart';
import 'protocol/pairing_proof.dart';
import 'ws_connection.dart';

typedef MessageCallback = void Function(DCMessage message);

/// UDP discovery port — clients listen here for server beacons.
const int discoveryPort = 41234;

/// A chunked message that stops growing for this long is dropped.
const _chunkIdleTimeout = Duration(seconds: 60);

/// A chunked message longer than this (UTF-16 code units) is dropped.
const _maxChunkedLength = 64 * 1024 * 1024;

const _trustLevels = {'loopback', 'pairing', 'none'};

class WsServer {
  WsServer({
    this.heartbeatInterval = const Duration(seconds: 10),
    this.heartbeatTimeout = const Duration(seconds: 30),
  });

  /// What this desktop implements of protocol v2, sent in `server:hello`.
  static const capabilities = [
    'heartbeat',
    'pairing',
    'correlation',
    'ack',
    'breakpoints',
    'chunk',
  ];

  /// How often devices that support it get `server:ping`; sent to SDKs as
  /// `heartbeatMs`.
  final Duration heartbeatInterval;

  /// A heartbeat-capable device silent for longer than this is dropped.
  final Duration heartbeatTimeout;

  /// The code apps pair with: the handshake ack proves this desktop knows
  /// it. Set from `pairingCodeProvider`.
  String pairingCode = '';

  HttpServer? _server;
  final Map<String, WsConnection> _connections = {};
  final _uuid = const Uuid();
  Timer? _heartbeatTimer;

  /// Messages still arriving as `client:chunk` pieces, per socket and id.
  final _partials =
      <WebSocket, Map<String, ({StringBuffer text, DateTime grewAt})>>{};

  // Stable identifier for this desktop machine. Generated once on first run
  // and persisted via AppPreferences so clients can detect when a cached host
  // points at a different machine (e.g. after switching between Simulator
  // and a real iPhone on the same network).
  String? _machineId;

  /// The desktop app's version, sent in the beacon, the HTTP reply and
  /// `server:hello`.
  String version = '';

  final _messageController = StreamController<DCMessage>.broadcast();
  final _connectionController = StreamController<DeviceInfo>.broadcast();
  final _disconnectionController = StreamController<String>.broadcast();

  Stream<DCMessage> get onMessage => _messageController.stream;
  Stream<DeviceInfo> get onConnection => _connectionController.stream;
  Stream<String> get onDisconnection => _disconnectionController.stream;

  Map<String, WsConnection> get connections => Map.unmodifiable(_connections);
  bool get isRunning => _server != null;
  int get port => _server?.port ?? 0;

  /// Stable identifier for this desktop — persists across restarts so clients
  /// can verify that a cached host actually points at *this* machine and not
  /// some other device that happened to claim the same IP.
  String get machineId {
    final cached = _machineId;
    if (cached != null) return cached;
    final prefs = AppPreferences().get<String>('machineId');
    if (prefs != null && prefs.isNotEmpty) {
      _machineId = prefs;
      return prefs;
    }
    final fresh = _uuid.v4();
    _machineId = fresh;
    // Fire-and-forget — AppPreferences persists asynchronously
    AppPreferences().set('machineId', fresh);
    return fresh;
  }

  // UDP broadcast beacon
  RawDatagramSocket? _udpSocket;
  Timer? _beaconTimer;

  Future<void> start({int port = AppConstants.defaultPort}) async {
    if (_server != null) return;

    _server = await HttpServer.bind(InternetAddress.anyIPv4, port);
    // A client resetting mid-accept (errno 22) shouldn't surface as an
    // uncaught error; the server keeps accepting either way.
    _server!.listen(_handleRequest, onError: (Object _) {});

    // Start UDP broadcast beacon so clients can auto-discover us
    _startBeacon(port);
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) => _heartbeat());
  }

  Future<void> stop() async {
    _stopBeacon();
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _partials.clear();
    final closing = Map.of(_connections);
    _connections.clear();
    for (final MapEntry(key: id, value: conn) in closing.entries) {
      _disconnectionController.add(id);
      conn.close().ignore();
    }
    await _server?.close(force: true);
    _server = null;
  }

  /// Pings the devices that support it, drops the ones gone silent, and
  /// drops chunked messages that stopped growing.
  void _heartbeat() {
    final now = DateTime.now();
    for (final conn in _connections.values.toList()) {
      if (!conn.deviceInfo.capabilities.contains('heartbeat')) continue;
      if (now.difference(conn.lastInbound) > heartbeatTimeout) {
        // A dead peer may never answer the close, so don't wait for it.
        _handleDisconnect(conn.socket);
        conn.close().ignore();
      } else {
        conn.send(DCMessage(
          id: _uuid.v4(),
          type: WsMessageTypes.serverPing,
          deviceId: 'server',
          timestamp: now.millisecondsSinceEpoch,
          payload: {'t': now.millisecondsSinceEpoch},
        ));
      }
    }
    for (final partials in _partials.values) {
      partials.removeWhere(
        (_, p) => now.difference(p.grewAt) > _chunkIdleTimeout,
      );
    }
  }

  /// Broadcast a UDP beacon every 2 seconds on all network interfaces.
  /// Clients listen on [discoveryPort] and extract server IP from datagram source.
  Future<void> _startBeacon(int wsPort) async {
    try {
      _udpSocket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        0, // OS picks an ephemeral port for sending
      );
      _udpSocket!.broadcastEnabled = true;

      _beaconTimer = Timer.periodic(const Duration(seconds: 2), (_) {
        final beacon = utf8.encode(jsonEncode({
          'type': 'devconnect_beacon',
          'port': wsPort,
          'machineId': machineId,
          'app': AppConstants.appName,
          'version': version,
        }));
        try {
          // Broadcast to 255.255.255.255 (limited broadcast)
          _udpSocket?.send(
            beacon,
            InternetAddress('255.255.255.255'),
            discoveryPort,
          );

          // Also send to each subnet broadcast (x.x.x.255) for networks
          // that block limited broadcast
          _sendSubnetBroadcasts(beacon);
        } catch (_) {}
      });
    } catch (_) {
      // UDP broadcast not available — clients fall back to subnet scanning
    }
  }

  Future<void> _sendSubnetBroadcasts(List<int> beacon) async {
    try {
      final interfaces = await NetworkInterface.list();
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          if (addr.type == InternetAddressType.IPv4 && !addr.isLoopback) {
            final parts = addr.address.split('.');
            if (parts.length == 4) {
              final subnetBroadcast =
                  '${parts[0]}.${parts[1]}.${parts[2]}.255';
              _udpSocket?.send(
                beacon,
                InternetAddress(subnetBroadcast),
                discoveryPort,
              );
            }
          }
        }
      }
    } catch (_) {}
  }

  void _stopBeacon() {
    _beaconTimer?.cancel();
    _beaconTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
  }

  void sendToDevice(String deviceId, DCMessage message) {
    final conn = _connections[deviceId];
    if (conn != null) {
      conn.send(message);
    }
  }

  void broadcastMessage(DCMessage message) {
    for (final conn in _connections.values) {
      conn.send(message);
    }
  }

  void _handleRequest(HttpRequest request) async {
    try {
      if (WebSocketTransformer.isUpgradeRequest(request)) {
        final remoteIp = request.connectionInfo?.remoteAddress.address;
        final socket = await WebSocketTransformer.upgrade(
          request,
          compression: CompressionOptions.compressionOff,
        );
        _handleWebSocket(socket, remoteIp);
      } else {
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({
            'app': AppConstants.appName,
            'version': version,
            'machineId': machineId,
            'connections': _connections.length,
          }));
        await request.response.close();
      }
    } catch (_) {
      // A failed upgrade or a client gone mid-reply: nothing to clean up.
    }
  }

  void _handleWebSocket(WebSocket socket, String? clientIp) {
    // Send hello (carries machineId so clients can verify server identity)
    final helloMsg = DCMessage(
      id: _uuid.v4(),
      type: WsMessageTypes.serverHello,
      deviceId: 'server',
      timestamp: DateTime.now().millisecondsSinceEpoch,
      payload: {
        'version': version,
        'machineId': machineId,
        'heartbeatMs': heartbeatInterval.inMilliseconds,
        'capabilities': capabilities,
      },
    );
    socket.add(jsonEncode(helloMsg.toJson()));

    /// Set by the handshake; until then only a handshake is taken.
    WsConnection? conn;

    /// Messages arriving in chunks, by id: each chunk is acked, and the last
    /// one hands the joined message on.
    void handle(String data) {
      final json = jsonDecode(data) as Map<String, dynamic>;
      if (json['type'] == WsMessageTypes.clientChunk) {
        final payload = json['payload'] as Map<String, dynamic>;
        final id = payload['id'] as String;
        final partials = _partials.putIfAbsent(socket, () => {});
        final text = (partials.remove(id)?.text ?? StringBuffer())
          ..write(payload['data'] as String);
        // Dropped without an ack, so the SDK gives the message up.
        if (text.length > _maxChunkedLength) return;
        socket.add(jsonEncode({
          'type': WsMessageTypes.serverChunkAck,
          'payload': {'id': id},
        }));
        if (payload['last'] == true) {
          handle(text.toString());
        } else {
          partials[id] = (text: text, grewAt: DateTime.now());
        }
        return;
      }
      final message = DCMessage.fromJson(json);
      final bound = conn;

      if (message.type == WsMessageTypes.clientHandshake) {
        conn ??= _handleHandshake(socket, message, clientIp);
      } else if (bound != null &&
          _connections[bound.deviceInfo.deviceId] == bound) {
        _messageController.add(
          message.copyWith(deviceId: bound.deviceInfo.deviceId),
        );
      }
    }

    // Listen for messages
    socket.listen(
      (data) {
        conn?.lastInbound = DateTime.now();
        try {
          handle(data as String);
        } catch (_) {
          // ignore malformed messages
        }
      },
      onDone: () {
        _handleDisconnect(socket);
      },
      onError: (error) {
        _handleDisconnect(socket);
      },
    );
  }

  /// Throws on a malformed handshake, which leaves the socket unbound.
  WsConnection _handleHandshake(
    WebSocket socket,
    DCMessage message,
    String? clientIp,
  ) {
    final payload = message.payload;
    final trust = payload['trust'];
    final nonce = payload['nonce'];
    final deviceInfo = DeviceInfo.fromJson(
      payload['deviceInfo'] as Map<String, dynamic>,
    ).copyWith(
      connectedAt: DateTime.now(),
      clientIp: clientIp,
      trust: trust is String && _trustLevels.contains(trust) ? trust : null,
      capabilities: [
        if (payload['capabilities'] case final List caps)
          for (final c in caps)
            if (c is String) c,
      ],
    );

    // Same id, name and IP: the app reconnecting (hot reload), whose old
    // socket goes. Another device claiming an id in use gets `<id>-2`, -3…
    var deviceId = deviceInfo.deviceId;
    for (var n = 2;; n++) {
      final other = _connections[deviceId];
      if (other == null || other.socket.readyState != WebSocket.open) break;
      if (other.deviceInfo.deviceName == deviceInfo.deviceName &&
          other.deviceInfo.clientIp == clientIp) {
        other.close().ignore();
        break;
      }
      deviceId = '${deviceInfo.deviceId}-$n';
    }
    final connection = WsConnection(
      socket: socket,
      deviceInfo: deviceInfo.copyWith(deviceId: deviceId),
    );

    // Fallback dedup: same clientIp + appName + platform + deviceName +
    // osVersion = same device (handles old SDK with random deviceId).
    // clientIp + appName alone isn't enough: every simulator / emulator on
    // this Mac shares the IP, so two of them would knock each other off.
    if (clientIp != null && deviceInfo.sdkVersion == null) {
      final appName = deviceInfo.appName;
      final staleIds = <String>[];
      for (final entry in _connections.entries) {
        if (entry.key != deviceId &&
            entry.value.deviceInfo.clientIp == clientIp &&
            entry.value.deviceInfo.appName == appName &&
            entry.value.deviceInfo.platform == deviceInfo.platform &&
            entry.value.deviceInfo.deviceName == deviceInfo.deviceName &&
            entry.value.deviceInfo.osVersion == deviceInfo.osVersion &&
            entry.value.socket != socket) {
          staleIds.add(entry.key);
          try { entry.value.socket.close(); } catch (_) {}
        }
      }
      for (final id in staleIds) {
        _connections.remove(id);
        _disconnectionController.add(id);
      }
    }

    _connections[deviceId] = connection;

    // Send handshake ack
    final ack = DCMessage(
      id: _uuid.v4(),
      type: WsMessageTypes.serverHandshakeAck,
      deviceId: 'server',
      timestamp: DateTime.now().millisecondsSinceEpoch,
      payload: {
        'sessionId': _uuid.v4(),
        'deviceId': deviceId,
        'heartbeatMs': heartbeatInterval.inMilliseconds,
        if (nonce is String)
          'pairingProof': pairingProof(pairingCode, nonce, machineId),
      },
    );
    socket.add(jsonEncode(ack.toJson()));

    _connectionController.add(connection.deviceInfo);
    return connection;
  }

  void _handleDisconnect(WebSocket socket) {
    _partials.remove(socket);
    String? disconnectedId;
    _connections.removeWhere((id, conn) {
      if (conn.socket == socket) {
        disconnectedId = id;
        return true;
      }
      return false;
    });
    if (disconnectedId != null) {
      _disconnectionController.add(disconnectedId!);
    }
  }

  Future<void> dispose() async {
    await stop();
    _messageController.close();
    _connectionController.close();
    _disconnectionController.close();
  }
}
