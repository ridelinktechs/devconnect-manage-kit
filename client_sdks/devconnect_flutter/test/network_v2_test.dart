import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:devconnect_manage_kit/devconnect_manage_kit.dart';
import 'package:devconnect_manage_kit/src/core/breakpoints.dart';
import 'package:devconnect_manage_kit/src/core/replay.dart';
import 'package:flutter_test/flutter_test.dart';

/// Payloads of the queued (pre-init) messages of [type].
List<Map<String, dynamic>> _sent(String type) => [
      for (final m in DevConnectClient.queuedMessages)
        if (m['type'] == type) m['payload'] as Map<String, dynamic>,
    ];

/// The first queued message of [type], once there is one.
Future<Map<String, dynamic>> _next(String type) async {
  for (var i = 0; i < 100; i++) {
    final sent = _sent(type);
    if (sent.isNotEmpty) return sent.first;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  throw TimeoutException('no $type');
}

/// What the test server got: method, path, headers and body.
typedef _Received = ({
  String method,
  String path,
  HttpHeaders headers,
  String body
});

/// The bits of Dio's RequestOptions the interceptor reads and edits.
class _DioOptions {
  _DioOptions(this.method, this.path, {this.data});
  String method;
  String path;
  Object? data;
  Uri get uri => Uri.parse(path);
  Map<String, dynamic> headers = {'accept': 'json'};
  Map<String, dynamic> queryParameters = {};
  final extra = <String, dynamic>{};
  final String? contentType = null;
}

class _DioHandler {
  final done = Completer<String>();
  Object? value;
  void next(Object? v) => done.complete('next');
  void reject(Object error, [bool callFollowing = false]) {
    value = error;
    done.complete('reject');
  }
}

/// Stands in for DioException.new.
class _DioError {
  _DioError({this.requestOptions, this.response, this.error, this.message});
  final Object? requestOptions, response, error;
  final String? message;
}

/// The bits of GetConnect's Request and Response the interceptor reads.
class _GetRequest {
  _GetRequest(this.method, this.url);
  final String method;
  final Uri url;
  final headers = <String, String>{};
}

class _GetResponse {
  _GetResponse(this.statusCode, this.body);
  final int statusCode;
  final Object? body;
  final headers = <String, String>{};
  final hasError = false;
  final String? statusText = null;
}

void main() {
  late HttpServer server;
  late String base;
  final received = <_Received>[];

  setUp(() async {
    DevConnectClient.queuedMessages.clear();
    setBreakpoints(null);
    received.clear();
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      received.add((
        method: request.method,
        path: request.uri.path,
        headers: request.headers,
        body: body,
      ));
      final response = request.response;
      try {
        if (request.uri.path == '/slow') {
          response.headers.contentType = ContentType.text;
          response.write('first');
          await response.flush();
          await Future<void>.delayed(const Duration(milliseconds: 200));
          response.write('second');
        } else {
          response.headers.contentType = ContentType.json;
          response.write('{"ok":true}');
        }
        await response.close();
      } catch (_) {
        // The app hung up first.
      }
    });
  });
  tearDown(() async {
    setBreakpoints(null);
    DevConnectClient.breakpointTimeoutMs = 60000;
    await server.close(force: true);
  });

  Future<T> withSdk<T>(Future<T> Function() body) =>
      HttpOverrides.runWithHttpOverrides(body, DevConnect.httpOverrides());

  /// POSTs [body] to [path] through the SDK; the response as text.
  Future<(int, String)> post(String path, String body,
          {Map<String, String> headers = const {}}) =>
      withSdk(() async {
        final client = HttpClient();
        try {
          final request = await client.postUrl(Uri.parse('$base$path'));
          headers.forEach(request.headers.set);
          request.write(body);
          final response = await request.close();
          return (
            response.statusCode,
            await utf8.decoder.bind(response).join()
          );
        } finally {
          client.close();
        }
      });

  group('breakpoints', () {
    test('a held request goes on as the desktop edited it', () async {
      setBreakpoints([
        {
          'id': 'b1',
          'method': 'POST',
          'urlPattern': '/orders',
          'stage': 'request'
        },
      ]);
      final result = post('/orders', '{"item":"tea"}', headers: {'x-a': '1'});
      final hit = await _next('client:breakpoint:hit');
      expect(hit['ruleId'], 'b1');
      expect(hit['stage'], 'request');
      expect(hit['request']['body'], '{"item":"tea"}');
      expect(hit['request']['headers']['x-a'], '1');
      expect(received, isEmpty);

      expect(
        resumeBreakpoint({
          'hitId': hit['hitId'],
          'action': 'continue',
          'request': {
            'method': 'PUT',
            'url': '$base/edited',
            'headers': {'x-b': '2'},
            'body': '{"item":"coffee"}',
          },
        }),
        isTrue,
      );
      expect((await result).$1, 200);
      expect(received.single.method, 'PUT');
      expect(received.single.path, '/edited');
      expect(received.single.body, '{"item":"coffee"}');
      expect(received.single.headers.value('x-b'), '2');
      expect(received.single.headers.value('x-a'), isNull);
      expect(resumeBreakpoint({'hitId': hit['hitId']}), isFalse);
    });

    test('a held response comes back as the desktop edited it', () async {
      setBreakpoints([
        {
          'id': 'b2',
          'method': '*',
          'urlPattern': 'orders',
          'stage': 'response'
        },
      ]);
      final result = post('/orders', 'x');
      final hit = await _next('client:breakpoint:hit');
      expect(hit['response'], {
        'status': 200,
        'headers':
            containsPair('content-type', 'application/json; charset=utf-8'),
        'body': '{"ok":true}',
      });
      resumeBreakpoint({
        'hitId': hit['hitId'],
        'action': 'continue',
        'response': {
          'status': 418,
          'headers': {'content-type': 'application/json'},
          'body': '{"ok":false}'
        },
      });
      expect(await result, (418, '{"ok":false}'));
      final done = await _next('client:network:request_complete');
      expect(done['statusCode'], 418);
      expect(done['responseBody'], {'ok': false});
    });

    test('abort fails the request; no answer in time lets it go on', () async {
      setBreakpoints([
        {
          'id': 'b3',
          'method': 'post',
          'urlPattern': '/orders',
          'stage': 'both'
        },
      ]);
      final aborted = post('/orders', 'x');
      final hit = await _next('client:breakpoint:hit');
      resumeBreakpoint({'hitId': hit['hitId'], 'action': 'abort'});
      await expectLater(aborted, throwsA(isA<HttpException>()));
      expect(received, isEmpty);
      expect((await _next('client:network:request_complete'))['error'],
          contains('Aborted by DevConnect breakpoint'));

      DevConnectClient.queuedMessages.clear();
      setBreakpoints([
        {'id': 'b4', 'method': '*', 'urlPattern': '/late', 'stage': 'request'},
      ]);
      DevConnectClient.breakpointTimeoutMs = 100;
      expect((await post('/late', 'as written')).$1, 200);
      expect(received.single.body, 'as written');
      expect((await _next('client:breakpoint:timeout'))['hitId'],
          (await _next('client:breakpoint:hit'))['hitId']);
    });

    test('Dio requests stop in the interceptor, edited or aborted', () async {
      setBreakpoints([
        {'id': 'b5', 'method': '*', 'urlPattern': 'api', 'stage': 'request'},
      ]);
      final dio = DevConnectDioInterceptor(errorFactory: _DioError.new);
      final options =
          _DioOptions('POST', 'https://api.x.dev/a', data: {'n': 1});
      final handler = _DioHandler();
      dio.onRequest(options, handler);
      final hit = await _next('client:breakpoint:hit');
      expect(hit['request']['body'], '{"n":1}');
      resumeBreakpoint({
        'hitId': hit['hitId'],
        'action': 'continue',
        'request': {
          'method': 'PATCH',
          'url': 'https://api.x.dev/b',
          'body': '{"n":2}'
        },
      });
      expect(await handler.done.future, 'next');
      expect([options.method, options.path, options.data],
          ['PATCH', 'https://api.x.dev/b', '{"n":2}']);

      DevConnectClient.queuedMessages.clear();
      final abortHandler = _DioHandler();
      dio.onRequest(_DioOptions('GET', 'https://api.x.dev/c'), abortHandler);
      final second = await _next('client:breakpoint:hit');
      resumeBreakpoint({'hitId': second['hitId'], 'action': 'abort'});
      expect(await abortHandler.done.future, 'reject');
      expect((abortHandler.value! as _DioError).message,
          'Aborted by DevConnect breakpoint');
    });
  });

  group('replay', () {
    test('sends the raw request unless edited, and says when it cannot',
        () async {
      await post('/orders', 'raw body',
          headers: {'content-type': 'text/plain', 'x-a': '1'});
      final id = (await _next('client:network:request_complete'))['requestId']
          as String;
      DevConnectClient.queuedMessages.clear();
      received.clear();

      expect(
          await replayRequest(
              {'requestId': id, 'url': '$base/orders', 'body': 'shown body'}),
          isNull);
      expect(received.single.body, 'raw body');
      expect(received.single.headers.value('x-a'), '1');
      expect((await _next('client:network:request_start'))['replayOf'], id);

      received.clear();
      expect(
        await replayRequest({
          'requestId': id,
          'edited': true,
          'method': 'PATCH',
          'url': '$base/edited',
          'headers': {'x-e': '1'},
          'body': 'edited',
        }),
        isNull,
      );
      expect(
          [received.single.method, received.single.path, received.single.body],
          ['PATCH', '/edited', 'edited']);

      expect(
          await replayRequest(
              {'requestId': 'gone', 'url': '$base/x', 'bodyReplayable': false}),
          'body_unavailable');
      DevConnectClient.queuedMessages.clear();
      await post('/big', 'x' * (maxReplayBody + 1));
      final big = (await _next('client:network:request_complete'))['requestId'];
      DevConnectClient.queuedMessages.clear();
      expect(await replayRequest({'requestId': big, 'url': '$base/big'}),
          'body_unavailable');
    });
  });

  group('reporting', () {
    test('a response the app stops reading, or that breaks, still completes',
        () async {
      await withSdk(() async {
        final client = HttpClient();
        final response =
            await (await client.getUrl(Uri.parse('$base/slow'))).close();
        await response.first;
        client.close();
      });
      final cancelled = await _next('client:network:request_complete');
      expect(cancelled['statusCode'], 200);
      expect(cancelled['error'], 'cancelled');

      // A server that promises 100 bytes and hangs up after 10.
      final broken = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(broken.close);
      broken.listen((socket) {
        socket.listen((_) {
          socket.write(
              'HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\n0123456789');
          socket.flush().then((_) => socket.destroy());
        });
      });
      DevConnectClient.queuedMessages.clear();
      await withSdk(() async {
        final client = HttpClient();
        final response = await (await client
                .getUrl(Uri.parse('http://127.0.0.1:${broken.port}/')))
            .close();
        await expectLater(
            response.drain<void>(), throwsA(isA<HttpException>()));
        client.close();
      });
      final failed = await _next('client:network:request_complete');
      expect(failed['statusCode'], 200);
      expect(failed['error'], contains('Connection closed'));
    });

    test('a request Dio reports is listed once, its marker never sent',
        () async {
      await withSdk(() async {
        final options = _DioOptions('GET', '$base/dio');
        DevConnectDioInterceptor().onRequest(options, _DioHandler());
        final id = options.extra['_dc_request_id'] as String;
        expect(options.headers['x-devconnect-request-id'], id);
        expect(_sent('client:network:request_start').single['requestHeaders'],
            {'accept': 'json'});

        final client = HttpClient();
        final request = await client.getUrl(options.uri);
        options.headers.forEach((k, v) => request.headers.set(k, '$v'));
        await (await request.close()).drain<void>();
        client.close();
      });
      expect(received.single.headers.value('x-devconnect-request-id'), isNull);
      expect(_sent('client:network:request_start'), hasLength(1));
      expect(_sent('client:network:request_complete'), isEmpty);
    });

    test('GetConnect pairs each response with its own request', () {
      final getx = DevConnect.getConnectInterceptor();
      final requestModifier = getx.requestModifier();
      final responseModifier = DevConnect.getConnectResponseModifier();
      final first = _GetRequest('GET', Uri.parse('https://x.dev/a'));
      final second = _GetRequest('POST', Uri.parse('https://x.dev/a'));
      requestModifier(first);
      requestModifier(second);
      responseModifier(second, _GetResponse(201, '{"id":2}'));
      responseModifier(first, _GetResponse(200, [1]));

      final ids = {
        for (final s in _sent('client:network:request_start'))
          s['method']: s['requestId'],
      };
      final done = _sent('client:network:request_complete');
      expect([
        for (final d in done) (d['method'], d['requestId'], d['statusCode'])
      ], [
        ('POST', ids['POST'], 201),
        ('GET', ids['GET'], 200),
      ]);
      expect(done.first['responseBody'], {'id': 2});
    });
  });

  test('raw bytes of a Dio upload stay out of the report but in the replay',
      () {
    final options = _DioOptions('POST', 'https://x.dev/up', data: Uint8List(4));
    DevConnectDioInterceptor().onRequest(options, _DioHandler());
    final start = _sent('client:network:request_start').single;
    expect(start['requestBody'], '<4 bytes>');
    expect(start['bodyReplayable'], isFalse);
  });
}
