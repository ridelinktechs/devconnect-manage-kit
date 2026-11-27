part of '../ws_message_handler.dart';

extension _DisplayMessages on WsMessageHandler {
  void _handleDisplay(DCMessage message) {
    final p = message.payload;
    final entry = DisplayEntry(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      name: _text(p['name']) ?? 'Display',
      timestamp: message.timestamp,
      value: p['value'],
      preview: _text(p['preview']),
      image: _string(p['image']),
      metadata: _object(p['metadata']),
    );
    _displayController.add(entry);
  }

  void _handleAsyncOperation(DCMessage message) {
    final p = message.payload;
    final entry = AsyncOperationEntry(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      operationType: _parseAsyncOpType(
        _string(p['operationType']) ?? 'custom',
      ),
      description: _text(p['description']) ?? '',
      status: _parseAsyncOpStatus(_string(p['status']) ?? 'start'),
      timestamp: message.timestamp,
      duration: _int(p['duration']),
      sagaName: _text(p['sagaName']),
      error: _text(p['error']),
      result: p['result'],
      metadata: _object(p['metadata']),
    );
    _asyncOpController.add(entry);
  }

  AsyncOperationType _parseAsyncOpType(String type) {
    switch (type) {
      case 'saga_take':
        return AsyncOperationType.sagaTake;
      case 'saga_put':
        return AsyncOperationType.sagaPut;
      case 'saga_call':
        return AsyncOperationType.sagaCall;
      case 'saga_fork':
        return AsyncOperationType.sagaFork;
      case 'saga_all':
        return AsyncOperationType.sagaAll;
      case 'saga_race':
        return AsyncOperationType.sagaRace;
      case 'saga_select':
        return AsyncOperationType.sagaSelect;
      case 'saga_delay':
        return AsyncOperationType.sagaDelay;
      case 'async_task':
        return AsyncOperationType.asyncTask;
      case 'background_job':
        return AsyncOperationType.backgroundJob;
      default:
        return AsyncOperationType.custom;
    }
  }

  AsyncOperationStatus _parseAsyncOpStatus(String status) {
    switch (status) {
      case 'resolve':
        return AsyncOperationStatus.resolve;
      case 'reject':
        return AsyncOperationStatus.reject;
      default:
        return AsyncOperationStatus.start;
    }
  }
}
