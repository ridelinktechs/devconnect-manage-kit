import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../../core/breakpoints.dart';
import '../../core/replay.dart';
import '../../devconnect_client.dart';
import 'body_capture.dart';
import 'http_client_interceptor.dart';
import 'mock_server_interceptor.dart';

/// Dio-compatible interceptor that auto-captures all HTTP requests.
///
/// This interceptor works by duck-typing - it implements the same interface
/// as Dio's Interceptor without depending on the Dio package directly.
///
/// Usage:
/// ```dart
/// import 'package:dio/dio.dart';
///
/// final dc = DevConnect.dioInterceptor(
///     responseFactory: Response.new, errorFactory: DioException.new);
/// dio.interceptors.add(InterceptorsWrapper(
///   onRequest: dc.onRequest,
///   onResponse: dc.onResponse,
///   onError: dc.onError,
/// ));
/// // All requests through this Dio instance are now captured!
/// ```
///
/// With `DevConnectHttpOverrides` installed too, the requests it reports
/// are left out there, so each shows once.
class DevConnectDioInterceptor {
  /// [responseFactory]: pass Dio's `Response.new` so desktop mock rules
  /// can answer requests (this package can't import Dio to build one).
  /// [errorFactory]: pass Dio's `DioException.new` so a breakpoint's Abort
  /// can fail a request; without it an aborted request goes on unchanged.
  DevConnectDioInterceptor({this.responseFactory, this.errorFactory});

  final Function? responseFactory;
  final Function? errorFactory;
  final _uuid = const Uuid();

  /// Called when a request is about to be sent.
  /// Compatible with Dio's InterceptorSendCallback.
  void onRequest(dynamic options, dynamic handler) {
    if (!DevConnectClient.enabled) return _next(handler, options);
    try {
      final requestId = _uuid.v4();
      final startTime = DateTime.now().millisecondsSinceEpoch;

      // Extract request info via duck typing
      final String method = '${options.method ?? 'GET'}'.toUpperCase();
      final String url = options.uri?.toString() ?? options.path ?? '';
      final headers = _headers(options.headers);
      final body = _body(options.data);
      final raw = _rawBody(options);

      // Store requestId on the options extras for later retrieval
      options.extra['_dc_request_id'] = requestId;
      options.extra['_dc_start_time'] = startTime;

      DevConnectClient.safeReportNetworkStart(
        requestId: requestId,
        method: method,
        url: url,
        headers: headers,
        body: body.body,
        startTime: startTime,
        bodyReplayable: body.exact && raw != null,
        bodyTruncated: body.truncated,
      );
      rememberRequest(requestId, method, url,
          headers.map((k, v) => MapEntry(k, '$v')), raw);
      if (HttpOverrides.current is DevConnectHttpOverrides) {
        options.headers[capturedHeader] = requestId;
      }

      final rule = responseFactory == null
          ? null
          : findMockMatch(
              method, url, headers.map((k, v) => MapEntry(k, '$v')));
      if (rule != null) {
        unawaited(_resolveMock(rule, options, handler, method, url, requestId));
        return;
      }
      final stop = breakpointFor('request', method, url);
      if (stop != null) {
        unawaited(_holdRequest(stop, options, handler, requestId, method, url,
            headers));
        return;
      }
    } catch (_) {}

    _next(handler, options);
  }

  /// Answers the request from a mock rule. `resolve(response, true)` runs
  /// the response interceptors (this one's onResponse included), so the
  /// mocked response is reported like a real one.
  Future<void> _resolveMock(MockRule rule, dynamic options, dynamic handler,
      String method, String url, String requestId) async {
    final dynamic response;
    try {
      response = Function.apply(responseFactory!, const [], {
        #requestOptions: options,
        #statusCode: rule.response.status,
        #data: _mockData(rule.response.body, options),
      });
      rule.response.headers?.forEach((k, v) => response.headers.set(k, v));
    } catch (_) {
      // Not Dio's Response.new — let the request hit the network.
      return _next(handler, options);
    }
    await buildMockResponse(rule, method: method, url: url, requestId: requestId);
    try {
      handler.resolve(response, true);
    } catch (_) {}
  }

  /// The mock body the way Dio hands it over for the request's responseType.
  static dynamic _mockData(String body, dynamic options) {
    var responseType = '';
    try {
      responseType = '${options.responseType}';
    } catch (_) {}
    if (responseType.endsWith('plain')) return body;
    if (responseType.endsWith('bytes')) return utf8.encode(body);
    try {
      return jsonDecode(body);
    } catch (_) {
      return body;
    }
  }

  /// Waits at a request breakpoint, then lets the request go on as the
  /// desktop edited it.
  Future<void> _holdRequest(String stop, dynamic options, dynamic handler,
      String requestId, String method, String url,
      Map<String, dynamic> headers) async {
    final data = options.data;
    final text = _text(data);
    final resume = await waitAtBreakpoint(
      ruleId: stop,
      stage: 'request',
      requestId: requestId,
      request: {'method': method, 'url': url, 'headers': headers, 'body': text},
    );
    try {
      if (resume?['action'] == 'abort' && errorFactory != null) {
        return _abort(handler, options, null);
      }
      final edit = resume?['request'];
      if (edit is Map) {
        if (edit['method'] is String) options.method = edit['method'];
        if (edit['url'] is String && edit['url'] != url) {
          // An absolute path makes Dio ignore baseUrl.
          options.path = edit['url'];
          options.queryParameters = <String, dynamic>{};
        }
        if (edit['headers'] is Map) {
          final marker = options.headers[capturedHeader];
          options.headers = <String, dynamic>{
            ...edit['headers'] as Map,
            if (marker != null) capturedHeader: marker,
          };
        }
        if (edit['body'] is String && (data == null || data is String || data is Map || data is List)) {
          options.data = edit['body'];
        }
      }
    } catch (_) {}
    _next(handler, options);
  }

  /// Called when a response is received.
  void onResponse(dynamic response, dynamic handler) {
    if (!DevConnectClient.enabled) return _next(handler, response);
    try {
      final options = response.requestOptions;
      final requestId = options?.extra?['_dc_request_id'];
      final stop = requestId is String
          ? breakpointFor('response', '${options.method ?? 'GET'}'.toUpperCase(),
              '${options.uri}')
          : null;
      if (stop != null) {
        unawaited(_holdResponse(stop, requestId as String, response, handler));
        return;
      }
      _reportResponse(response);
    } catch (_) {}
    _next(handler, response);
  }

  /// Waits at a response breakpoint; the desktop may edit the status, the
  /// headers and a text body.
  Future<void> _holdResponse(
      String stop, String requestId, dynamic response, dynamic handler) async {
    try {
      final options = response.requestOptions;
      final data = response.data;
      final resume = await waitAtBreakpoint(
        ruleId: stop,
        stage: 'response',
        requestId: requestId,
        request: {
          'method': '${options.method}'.toUpperCase(),
          'url': '${options.uri}',
          'headers': _headers(options.headers),
          'body': _text(options.data),
        },
        response: {
          'status': response.statusCode,
          'headers': _responseHeaders(response),
          'body': _text(data),
        },
      );
      if (resume?['action'] == 'abort' && errorFactory != null) {
        return _abort(handler, options, response);
      }
      final edit = resume?['response'];
      if (edit is Map) {
        if (edit['status'] is num) response.statusCode = (edit['status'] as num).toInt();
        if (edit['headers'] is Map) {
          response.headers.clear();
          (edit['headers'] as Map).forEach((k, v) => response.headers.set('$k', '$v'));
        }
        if (edit['body'] is String && data is! List<int>) {
          final body = edit['body'] as String;
          response.data = data is String ? body : _decodeOr(body);
        }
      }
      _reportResponse(response);
    } catch (_) {}
    _next(handler, response);
  }

  void _reportResponse(dynamic response) {
    final options = response.requestOptions;
    final int startTime = options?.extra?['_dc_start_time'] ??
        DateTime.now().millisecondsSinceEpoch;
    final request = _body(options?.data);
    final data = response.data;
    // A ResponseType.stream body is the app's to read: left out.
    final body = reportBody(
        data is String || data is Map || data is List ? data : null);
    DevConnectClient.safeReportNetworkComplete(
      requestId: options?.extra?['_dc_request_id'] ?? _uuid.v4(),
      method: '${options?.method ?? 'GET'}'.toUpperCase(),
      url: options?.uri?.toString() ?? '',
      statusCode: response.statusCode ?? 0,
      startTime: startTime,
      requestHeaders: _headers(options?.headers),
      responseHeaders: _responseHeaders(response),
      requestBody: request.body,
      responseBody: body.body,
      bodyReplayable: request.exact && _rawBody(options) != null,
      bodyTruncated: request.truncated || body.truncated,
    );
  }

  /// Request headers, nested Map/List values kept (the desktop inspector
  /// JSON-encodes them; toString() on `{apiKey: 'x'}` would lose its
  /// structure), DevConnect's own marker left out.
  static Map<String, dynamic> _headers(dynamic headers) => {
        if (headers is Map)
          for (final MapEntry(:key, :value) in headers.entries)
            if ('$key' != capturedHeader) '$key': value,
      };

  /// Response headers; a multi-value one (Set-Cookie) joined with ", ".
  static Map<String, dynamic> _responseHeaders(dynamic response) {
    try {
      final map = response.headers?.map;
      return {
        if (map is Map)
          for (final MapEntry(:key, :value) in map.entries)
            '$key': value is List ? value.join(', ') : value,
      };
    } catch (_) {
      return {};
    }
  }

  /// The request body as the desktop gets it: FormData by its fields and
  /// files, anything else by [reportBody].
  ReportedBody _body(dynamic data) {
    if (data == null || data is String || data is Map || data is List) {
      return reportBody(data);
    }
    return (body: _formData(data) ?? _string(data), exact: false, truncated: false);
  }

  /// The body as Dio sends it, for replays; null when that isn't known.
  static List<int>? _rawBody(dynamic options) {
    final data = options?.data;
    if (data == null) return const [];
    if (data is List<int>) return data;
    if (data is String) return utf8.encode(data);
    final type = '${options.contentType ?? options.headers['content-type'] ?? 'application/json'}';
    if ((data is Map || data is List) && type.contains('json')) {
      try {
        return utf8.encode(jsonEncode(data));
      } catch (_) {}
    }
    return null;
  }

  /// A body a breakpoint can show: text, JSON as text, else a placeholder.
  static String? _text(dynamic data) {
    if (data == null || data is String) return data;
    if (data is List<int>) return '<${data.length} bytes>';
    try {
      return jsonEncode(data);
    } catch (_) {
      return _string(data);
    }
  }

  static dynamic _decodeOr(String body) {
    try {
      return jsonDecode(body);
    } catch (_) {
      return body;
    }
  }

  /// FormData / multipart by duck typing (no Dio dependency); null when
  /// [data] isn't one.
  static Map<String, dynamic>? _formData(dynamic data) {
    try {
      final fields = data.fields;
      final files = data.files;
      if (fields is List || files is List) {
        final result = <String, dynamic>{};
        // Text fields: List<MapEntry<String, String>>
        if (fields is List) {
          for (final entry in fields) {
            try { result[entry.key.toString()] = entry.value.toString(); }
            catch (_) {}
          }
        }
        // File fields: List<MapEntry<String, MultipartFile>>
        if (files is List && files.isNotEmpty) {
          final fileList = <Map<String, dynamic>>[];
          for (final entry in files) {
            try {
              final file = entry.value;
              fileList.add({
                'key': entry.key.toString(),
                'filename': file.filename?.toString(),
                'contentType': file.contentType?.toString(),
                'length': file.length,
              });
            } catch (_) {}
          }
          result['_files'] = fileList;
        }
        if (result.isNotEmpty) {
          result['_contentType'] = 'multipart/form-data';
          return result;
        }
      }
    } catch (_) {}
    return null;
  }

  static String? _string(dynamic data) {
    try { return data.toString(); } catch (_) { return null; }
  }

  void _abort(dynamic handler, dynamic options, dynamic response) {
    try {
      handler.reject(Function.apply(errorFactory!, const [], {
        #requestOptions: options,
        #response: response,
        #error: breakpointAbortMessage,
        #message: breakpointAbortMessage,
      }));
    } catch (_) {
      _next(handler, response ?? options);
    }
  }

  static void _next(dynamic handler, dynamic value) {
    try {
      handler.next(value);
    } catch (_) {}
  }

  /// Called when an error occurs.
  void onError(dynamic error, dynamic handler) {
    if (!DevConnectClient.enabled) return _next(handler, error);
    try {
      final options = error.requestOptions;
      final int startTime = options?.extra?['_dc_start_time'] ??
          DateTime.now().millisecondsSinceEpoch;
      final request = _body(options?.data);
      final body = reportBody(error.response?.data);

      DevConnectClient.safeReportNetworkComplete(
        requestId: options?.extra?['_dc_request_id'] ?? _uuid.v4(),
        method: '${options?.method ?? 'GET'}'.toUpperCase(),
        url: options?.uri?.toString() ?? '',
        statusCode: error.response?.statusCode ?? 0,
        startTime: startTime,
        requestHeaders: _headers(options?.headers),
        requestBody: request.body,
        responseBody: body.body,
        bodyReplayable: request.exact && _rawBody(options) != null,
        bodyTruncated: request.truncated || body.truncated,
        error: error.message?.toString() ?? error.toString(),
      );
    } catch (_) {}

    _next(handler, error);
  }
}
