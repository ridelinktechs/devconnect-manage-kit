part of '../devconnect_client.dart';

/// What [_Commands._command] returns for a command that answered with a
/// result message of its own, so it gets no `client:command_ack`.
const _answered = '';

extension _Commands on DevConnectClient {
  void _onMessage(Map<String, dynamic> message) {
    final type = message['type'];
    final p = switch (message['payload']) {
      final Map<String, dynamic> payload => payload,
      _ => <String, dynamic>{},
    };
    switch (type) {
      case 'server:hello':
        return _onHello(p);
      case 'server:handshake_ack':
        return _onAck(p);
      case 'server:ping':
        if (_ready) _send('client:pong', {'t': p['t']});
        return;
      case 'server:chunk_ack':
        if (p['id'] == _bigId) _chunkAcked();
        return;
    }
    if (type is! String || !type.startsWith('server:')) return;
    final correlationId =
        (message['correlationId'] ?? message['id'])?.toString();
    if (!_trusted) return _answer(type, correlationId, 'not_paired');
    unawaited(() async {
      String? outcome;
      try {
        outcome = await _command(type, p, correlationId);
      } catch (e) {
        outcome = 'error: $e';
      }
      if (outcome != _answered) _answer(type, correlationId, outcome);
    }());
  }

  /// `client:command_ack`, or `client:command_rejected` with [reason].
  void _answer(String type, String? correlationId, [String? reason]) => _send(
        reason == null ? 'client:command_ack' : 'client:command_rejected',
        {'command': type, if (reason != null) 'reason': reason},
        correlationId: correlationId,
      );

  /// Runs a desktop command: null when applied, [_answered] when it sent a
  /// result of its own, else why it was refused.
  Future<String?> _command(
      String type, Map<String, dynamic> p, String? correlationId) async {
    void reply(String type, Map<String, dynamic> payload) =>
        _send(type, payload, correlationId: correlationId);
    switch (type) {
      case 'server:custom:command':
        final command = p['command'];
        final handler = _commandHandlers[command];
        if (handler == null) return 'no_handler';
        final args = p['args'];
        try {
          // Async handlers resolve before the result goes back.
          final result =
              await handler(args is Map<String, dynamic> ? args : null);
          reply('client:custom:command_result',
              {'command': command, 'result': result});
        } catch (e) {
          reply('client:custom:command_result',
              {'command': command, 'error': e.toString()});
        }
        return _answered;
      case 'server:layout:capture':
        try {
          reply('client:layout:snapshot', await captureLayout());
        } catch (e) {
          reply('client:layout:snapshot', {'error': e.toString()});
        }
        return _answered;
      case 'server:database:request_schema':
        reply('client:database:schema',
            {'databases': await server_commands.databaseSchemas(_databases)});
        return _answered;
      case 'server:database:query':
        reply(
            'client:database:query_result',
            await server_commands.runDatabaseQuery(_databases,
                p['database'] as String?, p['sql'] as String? ?? ''));
        return _answered;
      case 'server:storage:request_all':
      case 'server:storage:write':
      case 'server:storage:delete':
      case 'server:storage:clear':
        final failure = await server_commands.handleStorageCommand(
            DevConnectClient._storages, reply, type, p);
        return failure ??
            (type == 'server:storage:request_all' ? _answered : null);
      case 'server:redux:dispatch':
        return _callApp('onReduxDispatch', onReduxDispatch, p['action']);
      case 'server:state:restore':
        return _callApp('onStateRestore', onStateRestore, p['state']);
      case 'server:open_url':
        final url = p['url'];
        if (url is! String) return 'error: no url';
        server_commands.openUrl(url);
        return null;
      case 'server:network:throttle':
        DevConnectClient.setNetworkConditions(
          latencyMs: (p['latencyMs'] as num?)?.toInt() ?? 0,
          offline: p['offline'] == true,
        );
        return null;
      case 'server:network:replay':
        return replayRequest(p);
      case 'server:breakpoints:update':
        setBreakpoints(p['rules']);
        return null;
      case 'server:breakpoint:resume':
        return resumeBreakpoint(p)
            ? null
            : 'error: no request waits for this hit';
      case 'server:reload':
        // Flutter has no public hot reload outside the IDE;
        // reassembleApplication rebuilds every widget, as `flutter run -r`.
        (onReloadRequest ?? WidgetsBinding.instance.reassembleApplication)();
        return null;
      case 'server:hot_restart':
        // No public kill-and-relaunch either: apps that need state reset
        // set onHotRestartRequest.
        (onHotRestartRequest ??
            WidgetsBinding.instance.reassembleApplication)();
        return null;
    }
    final handlers = _serverHandlers[type];
    if (handlers == null) return 'unsupported';
    String? failure;
    for (final handler in handlers) {
      try {
        handler(p);
      } catch (e) {
        failure ??= 'error: $e';
      }
    }
    return failure;
  }

  /// Hands [value] to the app's [handler]; a throw also shows in the
  /// desktop's Console instead of vanishing.
  String? _callApp(String name, void Function(Map<String, dynamic>)? handler,
      Object? value) {
    if (handler == null) return 'no_handler';
    if (value is! Map<String, dynamic>) return 'error: $name needs a map';
    try {
      handler(value);
      return null;
    } catch (e, stack) {
      sendLog(
        level: 'error',
        message: '$name threw: $e',
        tag: 'DevConnect',
        stackTrace: '$stack',
      );
      return 'error: $e';
    }
  }
}
