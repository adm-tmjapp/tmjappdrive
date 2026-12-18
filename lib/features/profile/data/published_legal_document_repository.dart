import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'published_legal_documents_api.dart';

abstract interface class PublishedLegalDocumentStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class _PreferencesLegalDocumentStore implements PublishedLegalDocumentStore {
  late final _preferences = SharedPreferencesAsync();

  @override
  Future<String?> read(String key) => _preferences.getString(key);

  @override
  Future<void> write(String key, String value) =>
      _preferences.setString(key, value);
}

class PublishedLegalDocumentRepository {
  PublishedLegalDocumentRepository({
    required this.api,
    required this.environment,
    PublishedLegalDocumentStore? store,
  }) : _store = store ?? _PreferencesLegalDocumentStore();

  final PublishedLegalDocumentsApi api;
  final String environment;
  final PublishedLegalDocumentStore _store;

  static const _maxRecordBytes = 96 * 1024;
  static final _pending = <String, Future<void>>{};

  Future<PublishedLegalVersion?> load(PublishedLegalKind kind) async {
    final scope = jsonEncode([environment, api.uriFor(kind).toString()]);
    final key =
        'tmj.published-legal.v1.${base64Url.encode(utf8.encode(scope))}';
    PublishedLegalVersion? remote;
    try {
      remote = await api.fetch(kind);
      if (kind == PublishedLegalKind.usagePolicy && remote == null) return null;
    } catch (_) {
      // A network or decoding failure never invalidates a valid offline copy.
    }

    // Fetches can finish out of order across different screens. Serialize
    // reading and replacing a single slot, not network requests or other slots.
    final operation = (_pending[key] ?? Future<void>.value()).then(
      (_) => _merge(key, scope, remote),
    );
    final done = operation.then<void>(
      (_) {},
      onError: (Object error, StackTrace stack) {},
    );
    _pending[key] = done;
    try {
      return await operation;
    } finally {
      if (identical(_pending[key], done)) _pending.remove(key);
    }
  }

  Future<PublishedLegalVersion?> _merge(
    String key,
    String scope,
    PublishedLegalVersion? remote,
  ) async {
    PublishedLegalVersion? previous;
    var canCompare = false;
    try {
      final raw = await _store.read(key);
      canCompare = true;
      if (raw != null &&
          raw.length <= _maxRecordBytes &&
          utf8.encode(raw).length <= _maxRecordBytes) {
        final record = jsonDecode(raw);
        if (record is Map<String, dynamic> && record['scope'] == scope) {
          previous = PublishedLegalVersion.fromJson(record['document']);
        }
      }
    } catch (_) {
      // Invalid storage is ignored; if reading itself failed, do not overwrite.
    }
    if (remote == null) return previous?.asCached();
    if (previous != null) {
      if (remote.version < previous.version) return previous.asCached();
      // An equal version is immutable. Keep the original cached body.
      if (remote.version == previous.version) {
        return jsonEncode(remote.toJson()) == jsonEncode(previous.toJson())
            ? previous
            : previous.asCached();
      }
    }

    if (canCompare) {
      try {
        final raw = jsonEncode({'scope': scope, 'document': remote.toJson()});
        if (utf8.encode(raw).length <= _maxRecordBytes) {
          await _store.write(key, raw);
        }
      } catch (_) {
        // Storage availability must not prevent reading the online copy.
      }
    }
    return remote;
  }
}
