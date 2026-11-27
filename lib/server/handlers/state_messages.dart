part of '../ws_message_handler.dart';

extension _StateMessages on WsMessageHandler {
  void _handleState(DCMessage message) {
    final p = message.payload;
    final diffList = [
      if (p['diff'] case final List diff)
        for (final d in diff)
          if (d is Map)
            StateDiffEntry(
              path: _text(d['path']) ?? '',
              operation: _text(d['operation']) ?? '',
              oldValue: d['oldValue'],
              newValue: d['newValue'],
            ),
    ];

    final entry = StateChange(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      stateManagerType: _text(p['stateManager']) ?? 'unknown',
      actionName: _text(p['action']) ?? '',
      previousState: _object(p['previousState']) ?? {},
      nextState: _object(p['nextState']) ?? {},
      diff: diffList,
      timestamp: message.timestamp,
    );
    _stateController.add(entry);
  }

  /// A `client:state:snapshot` as an `@@snapshot` entry, so the app's state
  /// is known from the moment it connects, before its first change.
  void _handleStateSnapshot(DCMessage message) {
    final state = message.payload['state'];
    if (state is! Map<String, dynamic>) return;
    _stateController.add(
      StateChange(
        id: _uniqueOneShotId(message.id),
        deviceId: message.deviceId,
        stateManagerType:
            _text(message.payload['stateManager']) ?? 'unknown',
        actionName: '@@snapshot',
        nextState: state,
        timestamp: message.timestamp,
      ),
    );
  }
}
