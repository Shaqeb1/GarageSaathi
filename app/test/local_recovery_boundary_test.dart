import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:classic_automotive/data/job_draft_store.dart';
import 'package:classic_automotive/data/photo_store.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _TemporaryPaths extends PathProviderPlatform {
  _TemporaryPaths(this.directory);

  final Directory directory;

  @override
  Future<String?> getApplicationDocumentsPath() async => directory.path;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory directory;
  late PathProviderPlatform original;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('classic-recovery-boundary-');
    original = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _TemporaryPaths(directory);
  });

  tearDown(() async {
    PathProviderPlatform.instance = original;
    if (!directory.path.startsWith(Directory.systemTemp.path)) {
      throw StateError('Unexpected test directory');
    }
    await directory.delete(recursive: true);
  });

  test('recovers a staged draft when the confirmed draft is damaged', () async {
    const key = 'staging-owner-damaged-primary';
    final store = JobDraftStore();
    await store.write(key, {
      'pending': true,
      'key': 'same-request-key',
      'input': {'registration': 'MH01AB1234'},
    });

    final safeKey = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    final primary = File('${directory.path}/job-draft-$safeKey.json');
    final staged = File('${primary.path}.tmp');
    await primary.writeAsString('{not valid json');
    await staged.writeAsString(jsonEncode({
      'pending': true,
      'key': 'same-request-key',
      'input': {'registration': 'MH02CD5678'},
    }));

    expect(await store.read(key), {
      'pending': true,
      'key': 'same-request-key',
      'input': {'registration': 'MH02CD5678'},
    });
  });

  test('rejects malformed, duplicate and orphaned photo archives', () async {
    final store = PhotoStore('staging', 'archive-validation');
    const id = '0123456789abcdef0123456789abcdef';
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 1, 2, 3]);

    await expectLater(
      store.importArchive(Uint8List.fromList([1, 2, 3, 4])),
      throwsA(isA<Exception>()),
    );

    final duplicate = Archive()
      ..addFile(ArchiveFile.bytes('$id.jpg', jpeg))
      ..addFile(ArchiveFile.bytes('$id.jpg', jpeg))
      ..addFile(ArchiveFile.string(
        'manifest.json',
        jsonEncode({
          'version': 1,
          'namespace': 'staging',
          'photos': <Map<String, dynamic>>[],
        }),
      ));
    await expectLater(
      store.importArchive(ZipEncoder().encodeBytes(duplicate)),
      throwsFormatException,
    );

    final orphan = Archive()
      ..addFile(ArchiveFile.bytes('$id.jpg', jpeg))
      ..addFile(ArchiveFile.string(
        'manifest.json',
        jsonEncode({
          'version': 1,
          'namespace': 'staging',
          'photos': <Map<String, dynamic>>[],
        }),
      ));
    await expectLater(
      store.importArchive(ZipEncoder().encodeBytes(orphan)),
      throwsFormatException,
    );
  });

  test('rejects checksum damage and preserves verified photo recovery', () async {
    final source = PhotoStore('staging', 'photo-source');
    final receiver = PhotoStore('staging', 'photo-receiver');
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 9, 8, 7]);
    await source.add('job-verified', jpeg);
    final archive = await source.exportArchive();

    expect(await receiver.importArchive(archive), 1);
    final received = await receiver.list('job-verified');
    expect(received, hasLength(1));
    expect(
      await receiver.read(received.single['id'] as String),
      orderedEquals(jpeg),
    );
    expect(await receiver.importArchive(archive), 0);

    final damagedId = 'fedcba9876543210fedcba9876543210';
    final damagedBytes = Uint8List.fromList([0xff, 0xd8, 0xff, 0]);
    final damaged = Archive()
      ..addFile(ArchiveFile.bytes('$damagedId.jpg', damagedBytes))
      ..addFile(ArchiveFile.string(
        'manifest.json',
        jsonEncode({
          'version': 1,
          'namespace': 'staging',
          'photos': [
            {
              'id': damagedId,
              'jobId': 'job-damaged',
              'sha256': sha256.convert(jpeg).toString(),
              'capturedAt': '2026-12-11T00:00:00.000Z',
            },
          ],
        }),
      ));
    await expectLater(
      receiver.importArchive(ZipEncoder().encodeBytes(damaged)),
      throwsFormatException,
    );
    expect(await receiver.list('job-damaged'), isEmpty);
  });

  test('refuses to export a local photo that has no metadata record', () async {
    const namespace = 'staging';
    const ownerId = 'orphan-export';
    final directory = await _photoDirectory(namespace, ownerId);
    final orphanId = 'abcdefabcdefabcdefabcdefabcdefab';
    await File('${directory.path}/$orphanId.jpg').writeAsBytes(
      [0xff, 0xd8, 0xff, 1],
      flush: true,
    );

    await expectLater(
      PhotoStore(namespace, ownerId).exportArchive(),
      throwsFormatException,
    );
  });
}

Future<Directory> _photoDirectory(String namespace, String ownerId) async {
  final safeNamespace = base64Url
      .encode(utf8.encode('$namespace-$ownerId'))
      .replaceAll('=', '');
  return Directory('${directoryPathForTests()}/workshop-photos-$safeNamespace')
      .create(recursive: true);
}

// Kept as a test-only indirection so the helper does not depend on any
// private production path API. The active path provider is installed in setUp.
String directoryPathForTests() =>
    (PathProviderPlatform.instance as _TemporaryPaths).directory.path;
