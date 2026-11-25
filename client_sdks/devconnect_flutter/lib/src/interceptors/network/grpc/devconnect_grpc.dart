import 'package:uuid/uuid.dart';

import '../../../devconnect_client.dart';

/// Reports the end of a gRPC call: its [response], or the [error] it
/// failed with (a `GrpcError` gives its code name and message).
typedef GrpcCallEnd = void Function({Object? response, Object? error});

/// Reports a gRPC call to the desktop's gRPC tab without a `grpc`
/// dependency: `client:grpc_call_start` now, `client:grpc_call_end` when
/// the returned function runs (once; later calls do nothing).
///
/// [path] is the method's full name, `/package.Service/Method`.
GrpcCallEnd reportGrpcCall(
  String path, {
  Object? request,
  bool requestStreaming = false,
  bool responseStreaming = false,
}) {
  final callId = const Uuid().v4();
  final parts = path.replaceFirst(RegExp('^/'), '').split('/');
  final service = parts.first;
  final method = parts.length > 1 ? parts.skip(1).join('/') : path;
  final watch = Stopwatch()..start();
  DevConnectClient.safeSend('client:grpc_call_start', {
    'callId': callId,
    'service': service,
    'method': method,
    'fullMethod': path,
    'requestStreaming': requestStreaming,
    'responseStreaming': responseStreaming,
    if (request != null) 'request': '$request',
  });
  var ended = false;
  return ({Object? response, Object? error}) {
    if (ended) return;
    ended = true;
    String? read(String Function(dynamic error) field) {
      try {
        return field(error);
      } catch (_) {
        return null;
      }
    }

    final message = error == null ? null : read((e) => e.message) ?? '$error';
    DevConnectClient.safeSend('client:grpc_call_end', {
      'callId': callId,
      'service': service,
      'method': method,
      'latencyMs': watch.elapsedMilliseconds,
      'status': error == null ? 'OK' : read((e) => e.codeName) ?? 'UNKNOWN',
      if (response != null) 'response': '$response',
      if (message != null) ...{'statusDescription': message, 'error': message},
    });
  };
}
