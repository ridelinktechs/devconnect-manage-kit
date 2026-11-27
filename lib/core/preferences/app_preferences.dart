import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Simple file-backed preferences store.
///
/// Loads lazily via [init]; reads are synchronous after init, writes persist
/// asynchronously. Safe to call before [init] — reads return defaults, writes
/// are buffered in memory.
class AppPreferences {
  AppPreferences._internal();
  static final AppPreferences _instance = AppPreferences._internal();
  factory AppPreferences() => _instance;

  /// A store kept in [file] instead of the app support directory.
  @visibleForTesting
  AppPreferences.at(File file) : _file = file;

  File? _file;
  Map<String, dynamic> _data = {};
  bool _initialized = false;
  Future<void>? _writing;
  bool _dirty = false;

  Future<void> init() async {
    if (_initialized) return;
    try {
      final file = _file ??= File(
        '${(await getApplicationSupportDirectory()).path}/preferences.json',
      );
      if (await file.exists()) {
        try {
          final decoded = jsonDecode(await file.readAsString());
          if (decoded is! Map<String, dynamic>) {
            throw const FormatException('not a JSON object');
          }
          _data = decoded;
        } catch (e) {
          // Set aside, not overwritten by the next set: it holds every
          // setting, the device history and machineId.
          final kept =
              '${file.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}';
          await file.rename(kept);
          developer.log(
            'unreadable preferences kept as $kept',
            name: 'DevConnect',
            error: e,
          );
        }
      }
    } catch (_) {
      // Couldn't read the file or set it aside: never overwrite it.
      _file = null;
      _data = {};
    } finally {
      _initialized = true;
    }
  }

  T? get<T>(String key, [T? defaultValue]) {
    final v = _data[key];
    if (v is T) return v;
    return defaultValue;
  }

  Future<void> set(String key, dynamic value) {
    _data[key] = value;
    return _save();
  }

  /// One write at a time: sets made while a write runs share the next one,
  /// which saves the latest data.
  Future<void> _save() {
    if (_file == null) return Future.value();
    _dirty = true;
    return _writing ??= _flush();
  }

  Future<void> _flush() async {
    try {
      while (_dirty) {
        _dirty = false;
        final file = _file!;
        // A crash mid-write leaves the temp file broken, never the real one.
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsString(jsonEncode(_data), flush: true);
        await tmp.rename(file.path);
      }
    } catch (_) {
    } finally {
      _writing = null;
    }
  }
}
