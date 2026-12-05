import 'dart:async';
import 'dart:io';

/// A response served from memory: a mock rule's canned one, or one the
/// desktop edited at a breakpoint.
class SyntheticHttpResponse extends Stream<List<int>>
    implements HttpClientResponse {
  SyntheticHttpResponse(
      this.statusCode, Map<String, String> headers, List<int> body,
      {this.reasonPhrase = ''})
      : headers = _SyntheticHttpHeaders(headers, body.length),
        _body = body,
        cookies = [
          for (final value in headers.entries
              .where((e) => e.key.toLowerCase() == 'set-cookie')
              .map((e) => e.value))
            if (_cookie(value) case final cookie?) cookie,
        ];

  final List<int> _body;
  @override
  final int statusCode;
  @override
  final HttpHeaders headers;
  @override
  final String reasonPhrase;
  @override
  final List<Cookie> cookies;

  @override
  StreamSubscription<List<int>> listen(void Function(List<int> event)? onData,
          {Function? onError, void Function()? onDone, bool? cancelOnError}) =>
      Stream.value(_body).listen(onData,
          onError: onError, onDone: onDone, cancelOnError: cancelOnError);

  @override
  int get contentLength => _body.length;
  @override
  bool get isRedirect => false;
  @override
  List<RedirectInfo> get redirects => const [];
  @override
  bool get persistentConnection => false;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  X509Certificate? get certificate => null;
  @override
  HttpConnectionInfo? get connectionInfo => null;
  @override
  Future<HttpClientResponse> redirect(
          [String? method, Uri? url, bool? followLoops]) =>
      Future.error(UnsupportedError('A synthetic response cannot redirect'));
  @override
  Future<Socket> detachSocket() =>
      Future.error(UnsupportedError('A synthetic response has no socket'));
}

Cookie? _cookie(String value) {
  try {
    return Cookie.fromSetCookieValue(value);
  } catch (_) {
    return null;
  }
}

/// Headers of a synthetic response, names lower-cased like dart:io's.
class _SyntheticHttpHeaders implements HttpHeaders {
  _SyntheticHttpHeaders(Map<String, String> headers, this.contentLength) {
    headers.forEach(set);
    // The body is what it is: whole and uncompressed.
    removeAll(HttpHeaders.contentEncodingHeader);
    set(HttpHeaders.contentLengthHeader, contentLength);
    final type = value(HttpHeaders.contentTypeHeader);
    if (type != null) contentType = ContentType.parse(type);
  }

  final _values = <String, List<String>>{};

  @override
  DateTime? date, expires, ifModifiedSince;
  @override
  String? host;
  @override
  int? port;
  @override
  ContentType? contentType;
  @override
  int contentLength;
  @override
  bool persistentConnection = false, chunkedTransferEncoding = false;

  @override
  List<String>? operator [](String name) => _values[name.toLowerCase()];
  @override
  String? value(String name) => this[name]?.join(', ');
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) =>
      (_values[name.toLowerCase()] ??= []).add('$value');
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) =>
      _values[name.toLowerCase()] = ['$value'];
  @override
  void remove(String name, Object value) => this[name]?.remove('$value');
  @override
  void removeAll(String name) => _values.remove(name.toLowerCase());
  @override
  void forEach(void Function(String name, List<String> values) action) =>
      _values.forEach(action);
  @override
  void noFolding(String name) {}
  @override
  void clear() => _values.clear();
}
