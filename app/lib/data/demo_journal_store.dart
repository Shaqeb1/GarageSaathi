import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class DemoJournalSnapshot {
  const DemoJournalSnapshot({required this.entries, required this.metadata});

  final List<Map<String, Object?>> entries;
  final Map<String, Object?> metadata;
}

/// Durable, versioned storage for the offline synthetic-demo write journal.
///
/// This store is deliberately namespaced away from production/API data. The
/// repository owns replay and migration policy; this class only validates and
/// safely reads or replaces the journal document.
class DemoJournalStore {
  DemoJournalStore({Future<Directory> Function()? supportDirectoryProvider})
      : _supportDirectoryProvider = supportDirectoryProvider ?? getApplicationSupportDirectory;

  static const int formatVersion = 1;
  static const String directoryName = 'classic_automotive_demo';
  static const String fileName = 'demo_journal.json';

  final Future<Directory> Function() _supportDirectoryProvider;
  Future<void> _writeQueue = Future<void>.value();
  Future<File>? _fileFuture;

  /// Loads the journal entries in their original order and optional metadata.
  ///
  /// A missing journal represents a clean demo and returns empty entries and
  /// metadata.
  /// Invalid JSON or a future schema version throws instead of silently
  /// replacing demo history with an empty state.
  Future<DemoJournalSnapshot> load() async {
    await _writeQueue;
    return _readSnapshot(await _file());
  }

  Future<DemoJournalSnapshot> _readSnapshot(File file) async {
    final backup = _backupFile(file);
    if (!await file.exists()) {
      if (await backup.exists()) {
        final recovered = await _decodeFile(backup);
        await backup.rename(file.path);
        return recovered;
      } else {
        return const DemoJournalSnapshot(entries: [], metadata: {});
      }
    }

    try {
      return await _decodeFile(file);
    } on FormatException {
      // Only substitute a validated backup. Leave unsupported versions alone.
      if (!await backup.exists()) rethrow;
      final previous = await _decodeFile(backup);
      await backup.rename(file.path);
      return previous;
    }
  }

  Future<DemoJournalSnapshot> _decodeFile(File file) async {
    final source = await file.readAsString();
    final Object? decoded;
    try {
      decoded = jsonDecode(source);
    } on FormatException catch (error) {
      throw FormatException('The local demo journal contains invalid JSON: ${error.message}');
    }
    if (decoded is! Map) {
      throw const FormatException('The local demo journal root must be an object.');
    }

    final version = decoded['formatVersion'];
    if (version is! int || version != formatVersion) {
      throw UnsupportedError(
        'The local demo journal format $version is not supported (expected $formatVersion).',
      );
    }
    if (decoded.keys.any((key) => !const {'formatVersion', 'entries', 'metadata'}.contains(key))) {
      throw const FormatException('The local demo journal contains an unknown top-level field.');
    }
    final rawEntries = decoded['entries'];
    if (rawEntries is! List) {
      throw const FormatException('The local demo journal entries must be a list.');
    }

    final entries = <Map<String, Object?>>[];
    for (var index = 0; index < rawEntries.length; index++) {
      final raw = rawEntries[index];
      if (raw is! Map) {
        throw FormatException('The local demo journal entry $index must be an object.');
      }
      if (raw.keys.any((key) => !const {'kind', 'payload'}.contains(key))) {
        throw FormatException('The local demo journal entry $index contains an unknown field.');
      }
      final kind = raw['kind'];
      final payload = raw['payload'];
      if (kind is! String || kind.trim().isEmpty || payload is! Map) {
        throw FormatException(
          'The local demo journal entry $index must contain a non-empty kind and object payload.',
        );
      }
      final normalizedPayload = _copyJsonObject(payload, 'entry $index payload');
      entries.add({'kind': kind, 'payload': normalizedPayload});
    }
    final rawMetadata = decoded['metadata'] ?? const <String, Object?>{};
    if (rawMetadata is! Map) {
      throw const FormatException('The local demo journal metadata must be an object.');
    }
    final metadata = _copyJsonObject(rawMetadata, 'metadata');
    return DemoJournalSnapshot(
      entries: List.unmodifiable(entries),
      metadata: Map.unmodifiable(metadata),
    );
  }

  /// Replaces the journal with [entries].
  ///
  /// Each entry must have a non-empty `kind` and a JSON-compatible object
  /// `payload`. Calls on one store instance are serialized to prevent an older
  /// write from replacing a newer journal snapshot.
  Future<void> save(
    List<Map<String, Object?>> entries, {
    Map<String, Object?> metadata = const {},
  }) {
    final snapshot = <Map<String, Object?>>[];
    for (var index = 0; index < entries.length; index++) {
      final entry = entries[index];
      if (entry.keys.any((key) => !const {'kind', 'payload'}.contains(key))) {
        throw FormatException('The local demo journal entry $index contains an unknown field.');
      }
      final kind = entry['kind'];
      final payload = entry['payload'];
      if (kind is! String || kind.trim().isEmpty || payload is! Map) {
        throw FormatException(
          'The local demo journal entry $index must contain a non-empty kind and object payload.',
        );
      }
      snapshot.add({
        'kind': kind,
        'payload': _copyJsonObject(payload, 'entry $index payload'),
      });
    }
    final metadataSnapshot = _copyJsonObject(metadata, 'metadata');
    return _serialize(() async {
      final file = await _file();
      await file.parent.create(recursive: true);
      await _writeDocument(file, snapshot, metadataSnapshot);
    });
  }

  /// Replaces only the journal metadata while retaining the latest entries.
  ///
  /// The read, validation and write share the same serialized queue, so an
  /// earlier queued save cannot be lost between loading entries and writing
  /// the updated metadata.
  Future<void> saveMetadata(Map<String, Object?> metadata) {
    final metadataSnapshot = _copyJsonObject(metadata, 'metadata');
    return _serialize(() async {
      final file = await _file();
      final current = await _readSnapshot(file);
      await file.parent.create(recursive: true);
      await _writeDocument(file, current.entries, metadataSnapshot);
    });
  }

  /// Removes the journal and any incomplete temporary write.
  Future<void> clear() => _serialize(() async {
        final file = await _file();
        final temporary = _temporaryFile(file);
        final backup = _backupFile(file);
        // Remove the recovery copy first. If the process stops part-way
        // through reset, a later load must not restore data that was cleared.
        if (await backup.exists()) await backup.delete();
        if (await temporary.exists()) await temporary.delete();
        if (await file.exists()) await file.delete();
      });

  Future<void> _writeDocument(
    File file,
    List<Map<String, Object?>> entries,
    Map<String, Object?> metadata,
  ) async {
    final temporary = _temporaryFile(file);
    final backup = _backupFile(file);
    final document = jsonEncode({
      'formatVersion': formatVersion,
      'entries': entries,
      'metadata': metadata,
    });
    await temporary.writeAsString(document, flush: true);

    // Dart documents that rename removes an existing destination first, but
    // does not promise an atomic replacement across Windows and Android file
    // systems. Preserve the committed file as a recovery copy until the new
    // temp file has been renamed into place. All files stay in one directory
    // so each individual rename remains on the same filesystem.
    if (await backup.exists()) {
      if (await file.exists()) {
        await backup.delete();
      } else {
        await backup.rename(file.path);
      }
    }
    final hadCommittedFile = await file.exists();
    if (hadCommittedFile) await file.rename(backup.path);
    try {
      await temporary.rename(file.path);
    } catch (_) {
      if (!await file.exists() && await backup.exists()) {
        await backup.rename(file.path);
      }
      rethrow;
    }
    // Keep one previous, committed snapshot for recovery until the next save.
  }

  Future<File> _file() => _fileFuture ??= _supportDirectoryProvider().then(
        (directory) => File(
          '${directory.path}${Platform.pathSeparator}$directoryName'
          '${Platform.pathSeparator}$fileName',
        ),
      );

  static File _temporaryFile(File file) => File('${file.path}.tmp');

  static File _backupFile(File file) => File('${file.path}.bak');

  Future<void> _serialize(Future<void> Function() operation) {
    // A failed write should be reported to its caller without permanently
    // preventing a later explicit save or clear from recovering the store.
    final previous = _writeQueue.catchError((Object _) {});
    final next = previous.then((_) => operation());
    _writeQueue = next;
    return next;
  }

  static Map<String, Object?> _copyJsonObject(Map<dynamic, dynamic> source, String description) {
    final result = <String, Object?>{};
    for (final entry in source.entries) {
      if (entry.key is! String) {
        throw FormatException('The local demo journal $description has a non-string key.');
      }
      result[entry.key as String] = _copyJsonValue(entry.value, description);
    }
    return result;
  }

  static Object? _copyJsonValue(Object? value, String description) {
    if (value == null || value is String || value is bool) return value;
    if (value is num) {
      if (!value.isFinite) {
        throw FormatException('The local demo journal $description contains a non-finite number.');
      }
      return value;
    }
    if (value is List) {
      return value.map((item) => _copyJsonValue(item, description)).toList();
    }
    if (value is Map) return _copyJsonObject(value, description);
    throw FormatException(
      'The local demo journal $description contains a non-JSON value (${value.runtimeType}).',
    );
  }
}
