import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

class PhotoStore {
  PhotoStore(this.namespace, this.ownerId);
  final String namespace;
  final String ownerId;
  static const _maxPhotoBytes = 15 * 1024 * 1024;
  static const _maxArchiveBytes = 100 * 1024 * 1024;
  static final _validId = RegExp(r'^[a-f0-9]{32}$');

  Future<Directory> _directory() async {
    final root = await getApplicationDocumentsDirectory();
    final safeNamespace = base64Url
        .encode(utf8.encode('$namespace-$ownerId'))
        .replaceAll('=', '');
    return Directory('${root.path}/workshop-photos-$safeNamespace')
        .create(recursive: true);
  }

  String _id() => List.generate(
    16,
    (_) => Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ).join();

  Future<void> _writeAtomically(File target, List<int> bytes) async {
    final temporary = File('${target.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    try {
      await temporary.rename(target.path);
    } on FileSystemException {
      if (await target.exists()) await target.delete();
      await temporary.rename(target.path);
    }
  }

  Future<List<Map<String, dynamic>>> _metadata(Directory directory) async {
    final result = <Map<String, dynamic>>[];
    await for (final entity in directory.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final value = jsonDecode(await entity.readAsString());
      if (value is! Map<String, dynamic>) {
        throw const FormatException('Invalid photo metadata.');
      }
      result.add(value);
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> list(String jobId) async {
    final directory = await _directory();
    return (await _metadata(directory))
        .where((entry) => entry['jobId'] == jobId)
        .toList();
  }

  Future<Uint8List> read(String id) async {
    if (!_validId.hasMatch(id)) {
      throw const FormatException('Invalid photo ID.');
    }
    final directory = await _directory();
    return File('${directory.path}/$id.jpg').readAsBytes();
  }

  Future<void> add(String jobId, Uint8List bytes) async {
    if (bytes.length < 3 ||
        bytes.length > _maxPhotoBytes ||
        bytes[0] != 0xff ||
        bytes[1] != 0xd8) {
      throw const FormatException('Choose a JPEG photo smaller than 15 MB.');
    }
    final directory = await _directory();
    final id = _id();
    final metadata = {
      'id': id,
      'jobId': jobId,
      'sha256': sha256.convert(bytes).toString(),
      'capturedAt': DateTime.now().toUtc().toIso8601String(),
    };
    await _writeAtomically(File('${directory.path}/$id.jpg'), bytes);
    await _writeAtomically(
      File('${directory.path}/$id.json'),
      utf8.encode(jsonEncode(metadata)),
    );
  }

  Future<Uint8List> exportArchive() async {
    final directory = await _directory();
    final records = await _metadata(directory);
    final recordIds = records
        .where((record) => record['id'] is String)
        .map((record) => record['id'] as String)
        .toSet();
    // A process can stop after the image is flushed but before its manifest
    // entry is written. Refuse to export a silently incomplete archive so the
    // operator gets a concrete recovery signal.
    await for (final entity in directory.list()) {
      if (entity is File && entity.path.endsWith('.jpg')) {
        final id = entity.uri.pathSegments.last.replaceFirst(RegExp(r'\.jpg$'), '');
        if (!recordIds.contains(id)) {
          throw const FormatException(
            'A photo is present without metadata. Check device storage before exporting.',
          );
        }
      }
    }
    final archive = Archive();
    var total = 0;
    for (final record in records) {
      final id = record['id'];
      if (id is! String || !_validId.hasMatch(id)) {
        throw const FormatException('Invalid photo metadata.');
      }
      final bytes = await File('${directory.path}/$id.jpg').readAsBytes();
      total += bytes.length;
      if (total > _maxArchiveBytes ||
          sha256.convert(bytes).toString() != record['sha256']) {
        throw const FormatException(
          'A photo is missing, damaged, or the archive is too large.',
        );
      }
      archive.addFile(ArchiveFile.bytes('$id.jpg', bytes));
    }
    archive.addFile(
      ArchiveFile.string(
        'manifest.json',
        jsonEncode({'version': 1, 'namespace': namespace, 'photos': records}),
      ),
    );
    return ZipEncoder().encodeBytes(archive);
  }

  Future<int> importArchive(Uint8List bytes) async {
    if (bytes.length > _maxArchiveBytes) {
      throw const FormatException('Archive is larger than 100 MB.');
    }
    final archive = ZipDecoder().decodeBytes(bytes);
    if (archive.files.length > 1001 ||
        archive.files.any((file) => file.size > _maxPhotoBytes)) {
      throw const FormatException(
        'Archive contains too many files or an oversized photo.',
      );
    }
    final entries = <String, ArchiveFile>{};
    for (final file in archive.files) {
      if (!file.isFile || entries.containsKey(file.name) ||
          (file.name != 'manifest.json' &&
              !RegExp(r'^[a-f0-9]{32}\.jpg$').hasMatch(file.name))) {
        throw const FormatException('Archive contains an invalid or duplicate file.');
      }
      entries[file.name] = file;
    }
    final manifest = entries['manifest.json'];
    if (manifest == null || manifest.size > 1024 * 1024) {
      throw const FormatException('Archive manifest is missing or too large.');
    }
    final data = jsonDecode(utf8.decode(manifest.content));
    if (data is! Map<String, dynamic> ||
        data['version'] != 1 ||
        data['namespace'] != namespace ||
        data['photos'] is! List) {
      throw const FormatException('Unsupported photo archive.');
    }
    final directory = await _directory();
    final validated = <(Map<String, dynamic>, Uint8List)>[];
    var total = 0;
    final ids = <String>{};
    for (final raw in data['photos'] as List) {
      if (raw is! Map<String, dynamic> ||
          raw['id'] is! String ||
          raw['jobId'] is! String ||
          raw['sha256'] is! String ||
          raw['capturedAt'] is! String) {
        throw const FormatException('Invalid photo record.');
      }
      final id = raw['id'] as String;
      if (!_validId.hasMatch(id) || !ids.add(id) ||
          (raw['jobId'] as String).trim().isEmpty ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(raw['sha256'] as String) ||
          DateTime.tryParse(raw['capturedAt'] as String) == null) {
        throw const FormatException('Invalid or duplicate photo ID.');
      }
      final photo = entries['$id.jpg'];
      if (photo == null || !photo.isFile) {
        throw const FormatException('A photo is missing from the archive.');
      }
      total += photo.size;
      if (total > _maxArchiveBytes) {
        throw const FormatException('Archive contents are too large.');
      }
      final content = photo.content;
      if (content.length != photo.size ||
          content.length < 3 ||
          content.length > _maxPhotoBytes ||
          content[0] != 0xff ||
          content[1] != 0xd8 ||
          sha256.convert(content).toString() != raw['sha256']) {
        throw const FormatException('Photo checksum failed.');
      }
      validated.add((raw, content));
    }
    if (entries.length != ids.length + 1) {
      throw const FormatException('Archive contains photos absent from the manifest.');
    }
    for (final (record, _) in validated) {
      final id = record['id'] as String;
      final photo = File('${directory.path}/$id.jpg');
      final metadata = File('${directory.path}/$id.json');
      if (await photo.exists() || await metadata.exists()) {
        if (await photo.exists() &&
            sha256.convert(await photo.readAsBytes()).toString() != record['sha256']) {
          throw const FormatException(
            'A photo ID conflicts with an existing file.',
          );
        }
        if (await metadata.exists()) {
          final existing = jsonDecode(await metadata.readAsString());
          if (existing is! Map<String, dynamic> ||
              existing['id'] != id ||
              existing['jobId'] != record['jobId'] ||
              existing['sha256'] != record['sha256'] ||
              existing['capturedAt'] != record['capturedAt']) {
            throw const FormatException(
              'A photo ID conflicts with existing metadata.',
            );
          }
        }
      }
    }
    var imported = 0;
    for (final (record, content) in validated) {
      final id = record['id'] as String;
      final photo = File('${directory.path}/$id.jpg');
      final metadata = File('${directory.path}/$id.json');
      if (await photo.exists() && await metadata.exists()) {
        continue;
      }
      if (!await photo.exists()) await _writeAtomically(photo, content);
      await _writeAtomically(metadata, utf8.encode(jsonEncode(record)));
      imported++;
    }
    return imported;
  }
}
