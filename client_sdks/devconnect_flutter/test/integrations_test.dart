import 'dart:async';

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:flutter_test/flutter_test.dart';

/// Payloads of the queued (pre-init) messages of [type].
List<Map<String, dynamic>> _sent(String type) => [
      for (final m in DevConnectClient.queuedMessages)
        if (m['type'] == type) m['payload'] as Map<String, dynamic>,
    ];

class _Provider {
  _Provider(this.name);
  final String? name;
}

class _Context {
  _Context(this.provider);
  final _Provider provider;
}

/// Riverpod 3's ProviderObserver, as far as the mixin goes.
abstract base class _Riverpod3Observer {
  void didAddProvider(_Context context, Object? value) {}
  void didUpdateProvider(
      _Context context, Object? previousValue, Object? newValue) {}
  void didDisposeProvider(_Context context) {}
  void providerDidFail(_Context context, Object error, StackTrace stackTrace) {}
}

/// Riverpod 2's ProviderObserver, as far as the mixin goes.
abstract class _Riverpod2Observer {
  void didAddProvider(_Provider provider, Object? value, Object container) {}
  void didUpdateProvider(_Provider provider, Object? previousValue,
      Object? newValue, Object container) {}
  void didDisposeProvider(_Provider provider, Object container) {}
  void providerDidFail(_Provider provider, Object error, StackTrace stackTrace,
      Object container) {}
}

final class _Observer3 extends _Riverpod3Observer
    with DevConnectRiverpodObserver {}

class _Observer2 extends _Riverpod2Observer with DevConnectRiverpodObserver {}

/// The bits of a GetX Rx the helper uses.
class _Rx<T> {
  _Rx(this.value);
  T value;
  final _changes = StreamController<T>.broadcast(sync: true);
  StreamSubscription<T> listen(void Function(T value) onData) =>
      _changes.stream.listen(onData);
  void changed() => _changes.add(value);
}

class _GrpcError implements Exception {
  _GrpcError(this.codeName, this.message);
  final String codeName;
  final String? message;
}

/// A web_socket_channel WebSocketChannel, as far as the wrapper goes.
class _Channel {
  final incoming = StreamController<dynamic>();
  final sink = _Sink();
  int? closeCode;
  String? closeReason;
  Stream<dynamic> get stream => incoming.stream;
}

class _Sink {
  final sent = <dynamic>[];
  final closed = <Object?>[];
  void add(dynamic data) => sent.add(data);
  Future<void> close([int? code, String? reason]) async =>
      closed.addAll([code, reason]);
  Future<void> get done async {}
}

void main() {
  setUp(() => DevConnectClient.queuedMessages.clear());

  test('Riverpod 3 and 2 observers report what their providers do', () {
    final _Riverpod3Observer riverpod3 = _Observer3();
    riverpod3.didAddProvider(_Context(_Provider('counter')), 0);
    riverpod3.didUpdateProvider(_Context(_Provider('counter')), 0, 1);
    riverpod3.didDisposeProvider(_Context(_Provider('counter')));
    final _Riverpod2Observer riverpod2 = _Observer2();
    riverpod2.didUpdateProvider(_Provider(null), {'a': 1}, {'a': 2}, Object());
    riverpod2.providerDidFail(
        _Provider('user'), StateError('offline'), StackTrace.empty, Object());

    final changes = _sent('client:state:change');
    expect([
      for (final c in changes) c['action']
    ], [
      'counter added',
      'counter updated',
      'counter disposed',
      '_Provider updated',
    ]);
    expect(changes[1]['previousState'], {'value': '0'});
    expect(changes[1]['nextState'], {'value': '1'});
    expect(changes[3]['nextState'], {'a': 2});
    expect(changes.map((c) => c['stateManager']).toSet(), {'riverpod'});
    expect(_sent('client:log').single['message'],
        'user failed: Bad state: offline');
  });

  test('GetX: each new value of an Rx is a state change, lists copied',
      () async {
    final count = _Rx(0);
    final items = _Rx([1]);
    final subscriptions = [
      DevConnectGetX.observe('count', count),
      DevConnectGetX.observe('items', items),
    ];
    count
      ..value = 1
      ..changed();
    items.value.add(2);
    items.changed();
    DevConnectGetX.logWriter('Instance "CartController" has been created');

    final changes = _sent('client:state:change');
    expect([
      for (final c in changes) [c['action'], c['previousState'], c['nextState']]
    ], [
      [
        'count changed',
        {'value': 0},
        {'value': 1}
      ],
      [
        'items changed',
        {
          'value': [1]
        },
        {
          'value': [1, 2]
        }
      ],
    ]);
    expect(_sent('client:log').single['tag'], 'GetX');
    for (final s in subscriptions) {
      await s.cancel();
    }
  });

  test('a gRPC call reports its start and its end once', () {
    final end = DevConnect.reportGrpcCall('/helloworld.Greeter/SayHello',
        request: 'name: "Ada"');
    end(response: 'message: "Hello Ada"');
    end(response: 'again');
    DevConnect.reportGrpcCall('/helloworld.Greeter/SayHello')(
        error: _GrpcError('UNAVAILABLE', 'server down'));
    DevConnect.reportGrpcCall('/x.Y/Z', responseStreaming: true)(
        error: StateError('boom'));

    final start = _sent('client:grpc_call_start').first;
    expect(start, containsPair('service', 'helloworld.Greeter'));
    expect(start, containsPair('method', 'SayHello'));
    expect(start, containsPair('request', 'name: "Ada"'));
    final ends = _sent('client:grpc_call_end');
    expect(ends, hasLength(3));
    expect(ends[0]['callId'], start['callId']);
    expect(ends[0]['status'], 'OK');
    expect(ends[0]['response'], 'message: "Hello Ada"');
    expect(
        [ends[1]['status'], ends[1]['error']], ['UNAVAILABLE', 'server down']);
    // Any error with a message says it; one without, its toString().
    expect([ends[2]['status'], ends[2]['error']], ['UNKNOWN', 'boom']);
  });

  test('a wrapped WebSocketChannel reports open, frames and one close',
      () async {
    final inner = _Channel();
    final channel = DevConnectWebSocketChannel(inner, 'wss://x.dev/ws');
    final received = <dynamic>[];
    final done = Completer<void>();
    channel.stream.listen(received.add, onDone: done.complete);
    channel.sink.add('hello');
    inner.incoming.add('hi');
    await pumpEventQueue();
    await channel.sink.close(1000, 'bye');
    await inner.incoming.close();
    await done.future;

    expect(received, ['hi']);
    expect(inner.sink.sent, ['hello']);
    expect(inner.sink.closed, [1000, 'bye']);
    final events = [
      for (final m in DevConnectClient.queuedMessages)
        if ('${m['type']}'.startsWith('client:ws_'))
          '${m['type']} ${(m['payload'] as Map)['direction'] ?? ''}'.trim(),
    ];
    expect(events, [
      'client:ws_open',
      'client:ws_frame send',
      'client:ws_frame receive',
      'client:ws_close',
    ]);
    expect(_sent('client:ws_close').single['code'], 1000);
  });
}
