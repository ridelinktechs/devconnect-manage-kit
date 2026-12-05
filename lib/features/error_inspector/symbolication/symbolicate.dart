import 'dart:convert';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

/// One JavaScript stack frame: where it ran, or (once symbolicated) where
/// that code lives in the sources.
class JsFrame {
  final String? method;
  final String file;
  final int line;
  final int column;

  const JsFrame(this.method, this.file, this.line, this.column);

  /// Library code — dimmed, like Chrome's ignore list.
  bool get isLibrary => file.contains('node_modules');

  @override
  String toString() => 'at ${method ?? '<anonymous>'} ($file:$line:$column)';

  @override
  bool operator ==(Object other) =>
      other is JsFrame &&
      other.method == method &&
      other.file == file &&
      other.line == line &&
      other.column == column;

  @override
  int get hashCode => Object.hash(method, file, line, column);
}

// V8 / Hermes: `at fn (file:1:2)`, `at file:1:2`, `at fn (address at file:1:2)`.
final _v8 = RegExp(
  r'^\s*at (?:(.+?) \()?(?:address at )?(.+?):(\d+):(\d+)\)?\s*$',
);
// JSC / Safari: `fn@file:1:2`, `@file:1:2`.
final _jsc = RegExp(r'^\s*([^@\s]*)@(.+?):(\d+):(\d+)\s*$');

/// The frames of a React Native stack trace, in order; lines that aren't
/// frames (the message, `at apply (native)`) are skipped.
List<JsFrame> parseJsStack(String stack) => [
  for (final line in const LineSplitter().convert(stack))
    if ((_v8.firstMatch(line) ?? _jsc.firstMatch(line)) case final m?)
      JsFrame(
        (m[1] == null || m[1]!.isEmpty) ? null : m[1],
        m[2]!,
        int.parse(m[3]!),
        int.parse(m[4]!),
      ),
];

/// The Metro dev server that served [file] (a bundle URL), as the desktop
/// reaches it: an emulator's host alias is this machine.
Uri? metroOf(String file) {
  final uri = Uri.tryParse(file);
  if (uri == null || !uri.isScheme('http') || !uri.path.contains('.bundle')) {
    return null;
  }
  const hostAliases = {'10.0.2.2', '10.0.3.2'}; // Android emulator, Genymotion
  return Uri(
    scheme: 'http',
    host: hostAliases.contains(uri.host) ? 'localhost' : uri.host,
    port: uri.port,
  );
}

/// Maps [frames] to their sources: through the Metro that served the
/// bundle (dev builds), else the first of the uploaded [sourceMaps]
/// (release builds, best first) that knows any of them. Each map is as
/// the app sent it — see [SourceMapConsumer.decode] — and is parsed once
/// by its `id`. Null when nothing knows them.
Future<List<JsFrame>?> symbolicate(
  List<JsFrame> frames,
  Iterable<({String id, Object map})> sourceMaps, {
  http.Client? client,
}) async {
  if (frames.isEmpty) return null;
  final metro = frames.map((f) => metroOf(f.file)).nonNulls.firstOrNull;
  if (metro != null) {
    final viaMetro = await _metroSymbolicate(metro, frames, client);
    if (viaMetro != null) return viaMetro;
  }
  for (final (:id, :map) in sourceMaps) {
    final consumer = await _parsed(id, map);
    if (consumer == null) continue;
    final mapped = [
      for (final f in frames)
        if (consumer.lookup(f.line - 1, f.column - 1) case final p?)
          JsFrame(p.name ?? f.method, p.source, p.line, p.column)
        else
          f,
    ];
    if (!_sameFrames(mapped, frames)) return mapped;
  }
  return null;
}

/// Parsed source maps by id, most recently used last.
final _consumers = <String, Future<SourceMapConsumer?>>{};

/// Source map [id], parsed from [map] the first time it is asked for —
/// off the UI isolate, since a release map runs to megabytes.
Future<SourceMapConsumer?> _parsed(String id, Object map) {
  final consumer =
      _consumers.remove(id) ??
      Isolate.run(
        () => SourceMapConsumer.decode(map),
      ).catchError((Object _) => null);
  _consumers[id] = consumer;
  if (_consumers.length > 4) _consumers.remove(_consumers.keys.first);
  return consumer;
}

bool _sameFrames(List<JsFrame> a, List<JsFrame> b) {
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

Future<List<JsFrame>?> _metroSymbolicate(
  Uri metro,
  List<JsFrame> frames,
  http.Client? client,
) async {
  final c = client ?? http.Client();
  try {
    final res = await c
        .post(
          metro.replace(path: '/symbolicate'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'stack': [
              for (final f in frames)
                {
                  'file': f.file,
                  'lineNumber': f.line,
                  'column': f.column,
                  'methodName': f.method ?? '<anonymous>',
                },
            ],
          }),
        )
        .timeout(const Duration(seconds: 5));
    if (res.statusCode != 200) return null;
    final stack = (jsonDecode(res.body) as Map)['stack'] as List;
    return [
      for (final f in stack.cast<Map>())
        JsFrame(
          f['methodName'] as String?,
          '${f['file']}',
          (f['lineNumber'] as num?)?.toInt() ?? 0,
          (f['column'] as num?)?.toInt() ?? 0,
        ),
    ];
  } catch (_) {
    return null; // Metro not running or not reachable from here
  } finally {
    if (client == null) c.close();
  }
}

/// Reads a source map (v3): generated position → original position.
class SourceMapConsumer {
  final List<String> _sources;
  final List<String> _names;

  /// Per generated line, its segments as runs of five ints — generated
  /// column, source, line, column, name (-1 for none) — with absolute
  /// values, ordered by generated column. Flat, so a parsed release map
  /// stays small enough to keep.
  final List<Int32List> _lines;

  SourceMapConsumer._(this._sources, this._names, this._lines);

  factory SourceMapConsumer(Map<String, dynamic> map) {
    final root = map['sourceRoot'] as String? ?? '';
    final sources = [
      for (final s in map['sources'] as List? ?? const []) '$root$s',
    ];
    final names = [for (final n in map['names'] as List? ?? const []) '$n'];
    final lines = <Int32List>[];
    var source = 0, line = 0, column = 0, name = 0;
    for (final generatedLine in (map['mappings'] as String? ?? '').split(';')) {
      var generatedColumn = 0;
      final segments = <int>[];
      for (final segment in generatedLine.split(',')) {
        if (segment.isEmpty) continue;
        final v = _decodeVlq(segment);
        if (v.isEmpty) continue;
        generatedColumn += v[0];
        if (v.length < 4) continue; // maps to no source
        source += v[1];
        line += v[2];
        column += v[3];
        if (v.length > 4) name += v[4];
        segments.addAll([
          generatedColumn,
          source,
          line,
          column,
          v.length > 4 ? name : -1,
        ]);
      }
      lines.add(Int32List.fromList(segments));
    }
    return SourceMapConsumer._(sources, names, lines);
  }

  /// A source map as an app sends it: a JSON object, JSON text, or base64
  /// of UTF-8 JSON text (React Native); null when it is none of them.
  static SourceMapConsumer? decode(Object map) {
    try {
      var json = map;
      if (json is String) {
        final text = json.trim();
        json = jsonDecode(
          text.startsWith('{')
              ? text
              : utf8.decode(base64.decode(base64.normalize(text))),
        );
      }
      return json is Map
          ? SourceMapConsumer(json.cast<String, dynamic>())
          : null;
    } catch (_) {
      return null;
    }
  }

  /// Original position of the 0-based generated [line] / [column], or null.
  ({String source, int line, int column, String? name})? lookup(
    int line,
    int column,
  ) {
    if (line < 0 || line >= _lines.length) return null;
    final segments = _lines[line];
    // Last segment starting at or before [column].
    var lo = 0, hi = segments.length ~/ 5 - 1, found = -1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      if (segments[mid * 5] <= column) {
        found = mid;
        lo = mid + 1;
      } else {
        hi = mid - 1;
      }
    }
    if (found < 0) return null;
    final [_, source, sourceLine, sourceColumn, name] = segments.sublist(
      found * 5,
      found * 5 + 5,
    );
    if (source < 0 || source >= _sources.length) return null;
    return (
      source: _sources[source],
      line: sourceLine + 1,
      column: sourceColumn + 1,
      name: name >= 0 && name < _names.length ? _names[name] : null,
    );
  }

  static const _alphabet =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';

  static List<int> _decodeVlq(String segment) {
    final out = <int>[];
    var value = 0, shift = 0;
    for (final unit in segment.codeUnits) {
      final digit = _alphabet.indexOf(String.fromCharCode(unit));
      if (digit < 0) return out;
      value += (digit & 31) << shift;
      if (digit & 32 != 0) {
        shift += 5;
      } else {
        out.add(value & 1 == 1 ? -(value >> 1) : value >> 1);
        value = 0;
        shift = 0;
      }
    }
    return out;
  }
}
