class JobDraftStore {
  Future<Map<String, dynamic>?> read(String key) async => null;
  Future<void> write(String key, Map<String, dynamic> data) async {
    throw UnsupportedError('Draft storage is unavailable on this device.');
  }

  Future<void> delete(String key) async {}
}
