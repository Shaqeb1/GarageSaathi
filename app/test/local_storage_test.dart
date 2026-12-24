import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:classic_automotive/data/job_draft_store.dart';
import 'package:classic_automotive/data/photo_store.dart';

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
    directory = await Directory.systemTemp.createTemp('classic-local-storage-');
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

  test('persists drafts independently by user and preserves pending request keys', () async {
    final store = JobDraftStore();
    await store.write('staging-user-one', {'pending': true, 'key': 'retry-key', 'input': {'registration': 'MH01'}});
    expect(await store.read('staging-user-two'), isNull);
    expect(await store.read('staging-user-one'), {'pending': true, 'key': 'retry-key', 'input': {'registration': 'MH01'}});
    await store.write('staging-user-one', {'fields': {'registration': 'MH02'}});
    expect(await store.read('staging-user-one'), {'fields': {'registration': 'MH02'}});
    await store.delete('staging-user-one');
    expect(await store.read('staging-user-one'), isNull);
  });

  test('exports, imports and deduplicates photos while separating environments and users', () async {
    final source = PhotoStore('staging', 'staff');
    final receiver = PhotoStore('staging', 'owner');
    final differentEnvironment = PhotoStore('prod', 'owner');
    final jpeg = Uint8List.fromList([0xff, 0xd8, 0xff, 1, 2, 3]);
    await source.add('job-1', jpeg);
    expect(await receiver.list('job-1'), isEmpty);
    final archive = await source.exportArchive();
    expect(await receiver.importArchive(archive), 1);
    expect(await receiver.importArchive(archive), 0);
    final received = await receiver.list('job-1');
    expect(received, hasLength(1));
    expect(await receiver.read(received.single['id'] as String), jpeg);
    await expectLater(differentEnvironment.importArchive(archive), throwsFormatException);
    await expectLater(receiver.importArchive(Uint8List.fromList([1, 2, 3, 4])), throwsA(isA<Exception>()));
    expect(await receiver.list('job-1'), hasLength(1));
  });
}
