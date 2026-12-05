part of '../ws_message_handler.dart';

// Payload fields as the handlers read them: a field of an unexpected type
// is converted or read as absent, never thrown, so one odd field can't
// cost the whole message.

/// [v] if it is a string, else null: for ids and enum names.
String? _string(Object? v) => v is String ? v : null;

/// [v] as text people read: a string as is, anything else as JSON.
String? _text(Object? v) => switch (v) {
  null => null,
  final String s => s,
  _ => jsonEncode(v),
};

/// [v] as a JSON object: a map as is, anything else as `{'value': v}`.
Map<String, dynamic>? _object(Object? v) => switch (v) {
  null => null,
  final Map m => m.cast<String, dynamic>(),
  _ => {'value': v},
};

/// [v] as a whole number, if it is a number.
int? _int(Object? v) => v is num ? v.toInt() : null;
