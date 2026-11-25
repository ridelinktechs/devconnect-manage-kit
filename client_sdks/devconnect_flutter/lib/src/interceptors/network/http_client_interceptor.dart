import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:uuid/uuid.dart';

import '../../core/breakpoints.dart';
import '../../core/host_discovery.dart';
import '../../core/replay.dart';
import '../../devconnect_client.dart';
import 'body_capture.dart';
import 'mock_server_interceptor.dart';
import 'synthetic_http_response.dart';

/// HttpOverrides that globally intercepts ALL HttpClient requests.
///
/// This captures requests from http package, Firebase, OAuth2, image loading,
/// and ANY Dart code that uses HttpClient under the hood.
///
/// Usage:
/// ```dart
/// void main() async {
///   await DevConnect.init(appName: 'MyApp');
///   HttpOverrides.global = DevConnect.httpOverrides();
///   runApp(MyApp());
/// }
/// ```
///
/// This single line captures:
/// - http package requests (get, post, put, delete)
/// - Dio's default adapter, Chopper, Retrofit
/// - OAuth2 token requests
/// - Image.network() loading
/// - Any custom HttpClient usage
///
/// While DevConnect is off (release builds, `enabled: false`) the clients
/// it hands out are dart:io's own.
class DevConnectHttpOverrides extends HttpOverrides {
  final HttpOverrides? _previous;

  DevConnectHttpOverrides() : _previous = HttpOverrides.current;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final innerClient = _previous != null
        ? _previous!.createHttpClient(context)
        : super.createHttpClient(context);
    if (!DevConnectClient.enabled) return innerClient;
    return _DevConnectHttpClient(innerClient);
  }
}

/// A capturing client for a desktop replay of [replayOf]: reported once,
/// whatever HttpOverrides is installed.
HttpClient replayHttpClient(String replayOf) =>
    _DevConnectHttpClient(rawHttpClient(), replayOf: replayOf);

class _DevConnectHttpClient implements HttpClient {
  final HttpClient _inner;
  final String? _replayOf;

  _DevConnectHttpClient(this._inner, {String? replayOf}) : _replayOf = replayOf;

  // Intercept all request methods
  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async {
    final startTime = DateTime.now().millisecondsSinceEpoch;
    await _applyNetworkConditions(method, url, startTime);
    final request = await _inner.openUrl(method, url);
    return _DevConnectHttpClientRequest(this, request, method, url, startTime);
  }

  /// Holds a request back for the desktop's simulated network. One the
  /// simulated offline network refuses never gets a request, so it is
  /// reported as failed here.
  Future<void> _applyNetworkConditions(
      String method, Uri url, int startTime) async {
    try {
      await DevConnectClient.applyNetworkConditions(url);
    } on SocketException catch (e) {
      final requestId = const Uuid().v4();
      DevConnectClient.safeReportNetworkStart(
        requestId: requestId,
        method: method,
        url: url.toString(),
        headers: const {},
      );
      DevConnectClient.safeReportNetworkComplete(
        requestId: requestId,
        method: method,
        url: url.toString(),
        statusCode: 0,
        startTime: startTime,
        error: e.message,
      );
      rethrow;
    }
  }

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  Future<HttpClientRequest> postUrl(Uri url) => openUrl('POST', url);

  @override
  Future<HttpClientRequest> putUrl(Uri url) => openUrl('PUT', url);

  @override
  Future<HttpClientRequest> patchUrl(Uri url) => openUrl('PATCH', url);

  @override
  Future<HttpClientRequest> deleteUrl(Uri url) => openUrl('DELETE', url);

  @override
  Future<HttpClientRequest> headUrl(Uri url) => openUrl('HEAD', url);

  @override
  Future<HttpClientRequest> open(
      String method, String host, int port, String path) async {
    final startTime = DateTime.now().millisecondsSinceEpoch;
    await _applyNetworkConditions(method,
        Uri(scheme: 'http', host: host, port: port, path: path), startTime);
    final request = await _inner.open(method, host, port, path);
    return _DevConnectHttpClientRequest(
        this, request, method, request.uri, startTime);
  }

  @override
  Future<HttpClientRequest> get(String host, int port, String path) =>
      open('GET', host, port, path);

  @override
  Future<HttpClientRequest> post(String host, int port, String path) =>
      open('POST', host, port, path);

  @override
  Future<HttpClientRequest> put(String host, int port, String path) =>
      open('PUT', host, port, path);

  @override
  Future<HttpClientRequest> patch(String host, int port, String path) =>
      open('PATCH', host, port, path);

  @override
  Future<HttpClientRequest> delete(String host, int port, String path) =>
      open('DELETE', host, port, path);

  @override
  Future<HttpClientRequest> head(String host, int port, String path) =>
      open('HEAD', host, port, path);

  // Delegate all other properties/methods to inner client
  @override
  set autoUncompress(bool value) => _inner.autoUncompress = value;
  @override
  bool get autoUncompress => _inner.autoUncompress;
  @override
  set connectionTimeout(Duration? value) => _inner.connectionTimeout = value;
  @override
  Duration? get connectionTimeout => _inner.connectionTimeout;
  @override
  set idleTimeout(Duration value) => _inner.idleTimeout = value;
  @override
  Duration get idleTimeout => _inner.idleTimeout;
  @override
  set maxConnectionsPerHost(int? value) =>
      _inner.maxConnectionsPerHost = value;
  @override
  int? get maxConnectionsPerHost => _inner.maxConnectionsPerHost;
  @override
  set userAgent(String? value) => _inner.userAgent = value;
  @override
  String? get userAgent => _inner.userAgent;
  @override
  void addCredentials(
          Uri url, String realm, HttpClientCredentials credentials) =>
      _inner.addCredentials(url, realm, credentials);
  @override
  void addProxyCredentials(String host, int port, String realm,
          HttpClientCredentials credentials) =>
      _inner.addProxyCredentials(host, port, realm, credentials);
  @override
  set authenticate(
          Future<bool> Function(Uri url, String scheme, String? realm)? f) =>
      _inner.authenticate = f;
  @override
  set authenticateProxy(
          Future<bool> Function(
                  String host, int port, String scheme, String? realm)?
              f) =>
      _inner.authenticateProxy = f;
  @override
  set badCertificateCallback(
          bool Function(X509Certificate cert, String host, int port)?
              callback) =>
      _inner.badCertificateCallback = callback;
  @override
  void close({bool force = false}) => _inner.close(force: force);
  @override
  set connectionFactory(
          Future<ConnectionTask<Socket>> Function(
                  Uri url, String? proxyHost, int? proxyPort)?
              f) =>
      _inner.connectionFactory = f;
  @override
  set findProxy(String Function(Uri url)? f) => _inner.findProxy = f;
  @override
  set keyLog(Function(String line)? callback) => _inner.keyLog = callback;
}

/// dart:io headers (always String → List<String>) as one value per name.
Map<String, String> _headerMap(HttpHeaders headers) {
  final map = <String, String>{};
  headers.forEach((name, values) => map[name] = values.join(', '));
  return map;
}

/// Headers dart:io sets from the URL and body itself.
const _hopHeaders = {'host', 'content-length', 'transfer-encoding'};

/// Gives [target] exactly the [wanted] headers.
void _setHeaders(HttpHeaders target, Map wanted) {
  final names = <String>[];
  target.forEach((name, _) => names.add(name));
  final keep = {for (final name in wanted.keys) '$name'.toLowerCase()};
  for (final name in names) {
    if (!keep.contains(name) && !_hopHeaders.contains(name)) {
      target.removeAll(name);
    }
  }
  wanted.forEach((name, value) {
    if (!_hopHeaders.contains('$name'.toLowerCase())) {
      target.set('$name', '$value');
    }
  });
}

class _DevConnectHttpClientRequest implements HttpClientRequest {
  final _DevConnectHttpClient _client;
  final HttpClientRequest _inner;
  final String _method;
  final Uri _url;
  String _requestId = const Uuid().v4();
  final int _startTime;
  late final _body = BodyCapture(_inner.headers, forReplay: true);
  Future<HttpClientResponse>? _closeFuture;

  _DevConnectHttpClientRequest(
      this._client, this._inner, this._method, this._url, this._startTime);

  /// Decided once the headers are final: the first write, flush or close.
  bool _prepared = false;

  /// False for a request the Dio or GetX interceptor reports itself.
  bool _reported = true;
  MockRule? _mock;

  /// The request breakpoint holding this request back, if any.
  String? _stop;
  final _held = BytesBuilder(copy: false);

  /// Whether writes go straight to the network: not mocked, not held.
  bool get _forward => _mock == null && _stop == null;

  void _prepare() {
    if (_prepared) return;
    _prepared = true;
    if (_inner.headers.value(capturedHeader) case final id?) {
      _inner.headers.removeAll(capturedHeader);
      _requestId = id;
      _reported = false;
    }
    final headers = _headerMap(_inner.headers);
    if (_reported) {
      DevConnectClient.safeReportNetworkStart(
        requestId: _requestId,
        method: _method,
        url: _url.toString(),
        headers: headers,
        startTime: _startTime,
        replayOf: _client._replayOf,
      );
    }
    // A WebSocket handshake needs a real socket.
    if (headers.containsKey('upgrade')) return;
    // A mock match aborts the real request before anything is sent
    // (openUrl has already connected, so the host must still be reachable).
    _mock = findMockMatch(_method, _url.toString(), headers);
    if (_mock != null) {
      _inner.abort();
    } else if (_reported) {
      _stop = breakpointFor('request', _method, _url.toString());
    }
  }

  void _write(List<int> bytes, void Function() forward) {
    _prepare();
    _body.add(bytes);
    if (_stop != null) _held.add(bytes);
    if (_forward) forward();
  }

  @override
  Future<HttpClientResponse> close() {
    return _closeFuture ??= _doClose();
  }

  Future<HttpClientResponse> _doClose() async {
    _prepare();
    final requestHeaders = _headerMap(_inner.headers);
    if (_reported) {
      rememberRequest(_requestId, _method, _url.toString(), requestHeaders,
          _body.whole);
    }
    try {
      final mock = _mock;
      HttpClientResponse response;
      if (mock != null) {
        final mocked = await buildMockResponse(mock,
            method: _method, url: _url.toString(), requestId: _requestId);
        response = SyntheticHttpResponse(
            mocked.status, mocked.headers, utf8.encode(mocked.body));
      } else {
        response = _stop != null
            ? await _sendHeld(requestHeaders)
            : await _inner.close();
      }
      if (!_reported) return response;
      response = await _holdResponse(response, requestHeaders);
      return _DevConnectHttpClientResponse(response, _requestId, _method,
          _url.toString(), _startTime, requestHeaders, _body);
    } catch (e) {
      if (_reported) {
        final body = _body.report();
        DevConnectClient.safeReportNetworkComplete(
          requestId: _requestId,
          method: _method,
          url: _url.toString(),
          statusCode: 0,
          startTime: _startTime,
          requestHeaders: requestHeaders,
          requestBody: body.body,
          bodyReplayable: body.exact,
          bodyTruncated: body.truncated,
          error: e.toString(),
        );
      }
      rethrow;
    }
  }

  /// Waits at the request breakpoint, then sends the request as the
  /// desktop edited it (a binary body always as written).
  Future<HttpClientResponse> _sendHeld(Map<String, String> headers) async {
    final bytes = _held.takeBytes();
    final text = _body.text;
    final resume = await waitAtBreakpoint(
      ruleId: _stop!,
      stage: 'request',
      requestId: _requestId,
      request: {
        'method': _method,
        'url': _url.toString(),
        'headers': headers,
        'body': text ?? '<${bytes.length} bytes>',
      },
    );
    if (resume?['action'] == 'abort') {
      _inner.abort();
      throw const HttpException(breakpointAbortMessage);
    }
    final edit = resume?['request'] is Map ? resume!['request'] as Map : const {};
    final method = '${edit['method'] ?? _method}'.toUpperCase();
    final url = Uri.tryParse('${edit['url'] ?? _url}') ?? _url;
    final body = text != null && edit['body'] is String
        ? utf8.encode(edit['body'] as String)
        : bytes;
    var request = _inner;
    if (method != _method || url != _url) {
      _inner.abort();
      request = await _client._inner.openUrl(method, url)
        ..followRedirects = _inner.followRedirects
        ..maxRedirects = _inner.maxRedirects
        ..persistentConnection = _inner.persistentConnection;
    }
    _setHeaders(request.headers, edit['headers'] is Map ? edit['headers'] as Map : headers);
    request.contentLength = body.length;
    request.add(body);
    return request.close();
  }

  /// Waits at a response breakpoint; the desktop may edit the status, the
  /// headers and a text body.
  Future<HttpClientResponse> _holdResponse(
      HttpClientResponse response, Map<String, String> requestHeaders) async {
    final stop = breakpointFor('response', _method, _url.toString());
    if (stop == null) return response;
    final received = BodyCapture(response.headers, forReplay: true);
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      received.add(chunk);
      bytes.add(chunk);
    }
    final body = bytes.takeBytes();
    final text = received.text;
    final headers = _headerMap(response.headers);
    final resume = await waitAtBreakpoint(
      ruleId: stop,
      stage: 'response',
      requestId: _requestId,
      request: {
        'method': _method,
        'url': _url.toString(),
        'headers': requestHeaders,
        'body': _body.text,
      },
      response: {
        'status': response.statusCode,
        'headers': headers,
        'body': text ?? '<${body.length} bytes>',
      },
    );
    if (resume?['action'] == 'abort') {
      throw const HttpException(breakpointAbortMessage);
    }
    final edit = resume?['response'] is Map ? resume!['response'] as Map : const {};
    return SyntheticHttpResponse(
      (edit['status'] as num?)?.toInt() ?? response.statusCode,
      edit['headers'] is Map
          ? {
              for (final MapEntry(:key, :value) in (edit['headers'] as Map).entries)
                '$key': '$value',
            }
          : headers,
      text != null && edit['body'] is String
          ? utf8.encode(edit['body'] as String)
          : body,
      reasonPhrase: response.reasonPhrase,
    );
  }

  @override
  void add(List<int> data) => _write(data, () => _inner.add(data));

  @override
  void write(Object? object) =>
      _write(encoding.encode('$object'), () => _inner.write(object));

  // Delegate everything else
  @override
  bool get bufferOutput => _inner.bufferOutput;
  @override
  set bufferOutput(bool value) => _inner.bufferOutput = value;
  @override
  int get contentLength => _inner.contentLength;
  @override
  set contentLength(int value) => _inner.contentLength = value;
  @override
  Encoding get encoding => _inner.encoding;
  @override
  set encoding(Encoding value) => _inner.encoding = value;
  @override
  bool get followRedirects => _inner.followRedirects;
  @override
  set followRedirects(bool value) => _inner.followRedirects = value;
  @override
  int get maxRedirects => _inner.maxRedirects;
  @override
  set maxRedirects(int value) => _inner.maxRedirects = value;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  set persistentConnection(bool value) =>
      _inner.persistentConnection = value;
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  Uri get uri => _inner.uri;
  @override
  String get method => _inner.method;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  Future<HttpClientResponse> get done => close();
  @override
  void addError(Object error, [StackTrace? stackTrace]) =>
      _inner.addError(error, stackTrace);
  @override
  Future addStream(Stream<List<int>> stream) {
    _prepare();
    if (!_forward) return stream.forEach(add);
    return _inner.addStream(stream.map((data) {
      _body.add(data);
      return data;
    }));
  }
  @override
  void writeAll(Iterable objects, [String separator = ""]) => _write(
      encoding.encode(objects.join(separator)),
      () => _inner.writeAll(objects, separator));
  @override
  void writeCharCode(int charCode) => _write(
      encoding.encode(String.fromCharCode(charCode)),
      () => _inner.writeCharCode(charCode));
  @override
  void writeln([Object? object = ""]) =>
      _write(encoding.encode('$object\n'), () => _inner.writeln(object));
  @override
  Future flush() {
    _prepare();
    return _forward ? _inner.flush() : Future.value();
  }
  @override
  void abort([Object? exception, StackTrace? stackTrace]) =>
      _inner.abort(exception, stackTrace);
}

class _DevConnectHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  final HttpClientResponse _inner;
  final String _requestId;
  final String _method;
  final String _url;
  final int _startTime;
  final Map<String, dynamic> _requestHeaders;
  final BodyCapture _request;
  bool _reported = false;
  late final _body = BodyCapture(_inner.headers);

  _DevConnectHttpClientResponse(
    this._inner,
    this._requestId,
    this._method,
    this._url,
    this._startTime,
    this._requestHeaders,
    this._request,
  );

  /// Reports the round trip once: when the body ends, fails ([error]), or
  /// the app stops reading it (`cancelled`).
  void _reportComplete([String? error]) {
    if (_reported) return;
    _reported = true;
    final request = _request.report();
    final response = _body.report();
    DevConnectClient.safeReportNetworkComplete(
      requestId: _requestId,
      method: _method,
      url: _url,
      statusCode: _inner.statusCode,
      startTime: _startTime,
      requestHeaders: _requestHeaders,
      responseHeaders: _headerMap(_inner.headers),
      requestBody: request.body,
      responseBody: response.body,
      bodyReplayable: request.exact,
      bodyTruncated: request.truncated || response.truncated,
      error: error,
    );
  }

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    // Capture and report inside the stream, not in the subscriber's
    // handlers: onData reassignment, drain() and asFuture() replace those.
    StreamSubscription<List<int>>? source;
    final out = StreamController<List<int>>(sync: true);
    out
      ..onListen = () {
        source = _inner.listen(
          (data) {
            _body.add(data);
            out.add(data);
          },
          onError: (Object error, StackTrace stackTrace) {
            _reportComplete('$error');
            out.addError(error, stackTrace);
          },
          onDone: () {
            _reportComplete();
            out.close();
          },
        );
      }
      ..onPause = (() => source?.pause())
      ..onResume = (() => source?.resume())
      ..onCancel = () {
        // Also runs after the body ends, when the report is already out.
        _reportComplete('cancelled');
        return source?.cancel();
      };
    return out.stream.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
  }

  // Delegate all properties
  @override
  int get statusCode => _inner.statusCode;
  @override
  String get reasonPhrase => _inner.reasonPhrase;
  @override
  int get contentLength => _inner.contentLength;
  @override
  HttpHeaders get headers => _inner.headers;
  @override
  bool get isRedirect => _inner.isRedirect;
  @override
  bool get persistentConnection => _inner.persistentConnection;
  @override
  List<Cookie> get cookies => _inner.cookies;
  @override
  X509Certificate? get certificate => _inner.certificate;
  @override
  HttpConnectionInfo? get connectionInfo => _inner.connectionInfo;
  @override
  HttpClientResponseCompressionState get compressionState =>
      _inner.compressionState;
  @override
  List<RedirectInfo> get redirects => _inner.redirects;
  @override
  Future<HttpClientResponse> redirect(
          [String? method, Uri? url, bool? followLoops]) =>
      _inner.redirect(method, url, followLoops);
  @override
  Future<Socket> detachSocket() => _inner.detachSocket();
}
