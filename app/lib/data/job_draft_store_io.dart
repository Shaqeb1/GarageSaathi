import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

class JobDraftStore {
  Future<File> _file(String key) async {
    final directory = await getApplicationDocumentsDirectory();
    final safeKey = base64Url.encode(utf8.encode(key)).replaceAll('=', '');
    return File('${directory.path}/job-draft-$safeKey.json');
  }

  Future<Map<String, dynamic>?> read(String key) async {
    final file = await _file(key);
    final temporary = File('${file.path}.tmp');
    // A completed file normally wins because it may contain a request already
    // sent to the server. If that file is damaged after a process interruption,
    // fall back to the flushed temporary file so a user can still recover the
    // intake instead of losing it to a parse error.
    FormatException? failure;
    for (final source in [file, temporary]) {
      if (!await source.exists()) continue;
      try {
        final decoded = jsonDecode(await source.readAsString());
        if (decoded is Map<String, dynamic>) return decoded;
        failure = const FormatException('Invalid draft');
      } on FormatException catch (error) {
        failure = error;
      } on IOException catch (error) {
        failure = FormatException('Unable to read draft: $error');
      }
    }
    if (failure != null) throw failure;
    return null;
  }

  Future<void> write(String key, Map<String, dynamic> data) async {
    final file = await _file(key);
    final temporary = File('${file.path}.tmp');
    await temporary.writeAsString(jsonEncode(data), flush: true);
    // Windows does not replace an existing destination during rename. The
    // temporary file is fully flushed before the small replacement window so
    // a process interruption leaves either the previous confirmed draft or a
    // recoverable .tmp file, never a half-written JSON document.
    try {
      await temporary.rename(file.path);
    } on FileSystemException {
      if (await file.exists()) await file.delete();
      await temporary.rename(file.path);
    }
  }

  Future<void> delete(String key) async {
    final file = await _file(key);
    final temporary = File('${file.path}.tmp');
    // Remove the staged file first. If cleanup fails, leave the confirmed
    // draft in place so the original request can still be retried safely.
    if (await temporary.exists()) await temporary.delete();
    if (await file.exists()) await file.delete();
  }
}
