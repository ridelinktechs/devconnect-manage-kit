part of '../ws_message_handler.dart';

/// Parses the wire `storageType` string into the [StorageType] enum
/// plus an optional instance/namespace [storeId].
///
/// SDKs may send `<type>:<storeId>` to distinguish between multiple
/// instances of the same backend — e.g. two MMKV instances
/// (`mmkv:user-storage` and `mmkv:settings`), a named SharedPreferences
/// file or a `user_defaults:<suite>`. Bare `<type>` strings leave
/// [storeId] null. The base type matches in snake_case or camelCase, in
/// any case; the label is preserved verbatim. Unrecognised bases are
/// [StorageType.custom].
({StorageType storageType, String? storeId}) parseStorageTypeAndStoreId(
  String raw,
) {
  final colon = raw.indexOf(':');
  final tail = colon < 0 ? '' : raw.substring(colon + 1).trim();
  final base = (colon < 0 ? raw : raw.substring(0, colon))
      .trim()
      .toLowerCase()
      .replaceAll('_', '');
  final type = switch (base) {
    'encryptedstorage' || 'keychain' => StorageType.secureStorage,
    _ => StorageType.values.firstWhere(
      (t) => t.name.toLowerCase() == base,
      orElse: () => StorageType.custom,
    ),
  };
  return (storageType: type, storeId: tail.isEmpty ? null : tail);
}

extension _StorageMessages on WsMessageHandler {
  void _handleStorage(DCMessage message) {
    final p = message.payload;
    final parsed = parseStorageTypeAndStoreId(
      _string(p['storageType']) ?? '',
    );
    final entry = StorageEntry(
      id: _uniqueOneShotId(message.id),
      deviceId: message.deviceId,
      storageType: parsed.storageType,
      storeId: parsed.storeId,
      key: _text(p['key']) ?? '',
      value: p['value'],
      operation: _string(p['operation']) ?? 'read',
      timestamp: message.timestamp,
    );
    _storageController.add(entry);
  }
}
