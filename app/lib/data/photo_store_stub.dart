import 'dart:typed_data';

class PhotoStore {
  PhotoStore(this.namespace, this.ownerId);
  final String namespace;
  final String ownerId;
  Future<List<Map<String, dynamic>>> list(String jobId) async => [];
  Future<Uint8List> read(String id) async =>
      throw UnsupportedError('Photo storage is unavailable on this device.');
  Future<void> add(String jobId, Uint8List bytes) async =>
      throw UnsupportedError('Photo storage is unavailable on this device.');
  Future<Uint8List> exportArchive() async =>
      throw UnsupportedError('Photo storage is unavailable on this device.');
  Future<int> importArchive(Uint8List bytes) async =>
      throw UnsupportedError('Photo storage is unavailable on this device.');
}
