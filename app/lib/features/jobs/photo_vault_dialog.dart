import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/photo_store.dart';

class PhotoVaultDialog extends StatefulWidget {
  const PhotoVaultDialog({
    super.key,
    required this.jobId,
    required this.environment,
    required this.ownerId,
  });
  final String jobId;
  final String environment;
  final String ownerId;

  @override
  State<PhotoVaultDialog> createState() => _PhotoVaultDialogState();
}

class _PhotoVaultDialogState extends State<PhotoVaultDialog> {
  late final PhotoStore _store;
  late Future<List<Map<String, dynamic>>> _photos;
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _store = PhotoStore(widget.environment, widget.ownerId);
    _photos = _store.list(widget.jobId);
  }

  Future<void> _run(Future<void> Function() operation, {required String failureMessage}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await operation();
      if (mounted) setState(() => _photos = _store.list(widget.jobId));
    } catch (_) {
      if (mounted) setState(() => _error = failureMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _capture() => _run(() async {
    final image = await ImagePicker().pickImage(
      source: ImageSource.camera,
      imageQuality: 75,
      maxWidth: 1920,
      maxHeight: 1920,
    );
    if (image == null) {
      if (mounted) setState(() => _message = 'Camera cancelled; no photo was saved.');
      return;
    }
    await _store.add(widget.jobId, await image.readAsBytes());
    if (mounted) setState(() => _message = 'Photo saved on this device.');
  }, failureMessage: 'Photo save could not be confirmed. Check camera permission and storage, then review the photo list before retrying.');

  Future<void> _export() => _run(() async {
    final bytes = await _store.exportArchive();
    final savedPath = await FilePicker.saveFile(
      fileName: 'workshop-photo-archive.zip',
      bytes: bytes,
      mimeType: 'application/zip',
      allowedExtensions: ['zip'],
    );
    if (mounted) {
      setState(() => _message = savedPath == null
        ? 'Export cancelled; no archive was saved.'
        : 'Archive saved. Keep it somewhere secure and verify it on the recovery device.');
    }
  }, failureMessage: 'Archive could not be saved. Check device storage and try again.');

  Future<void> _import() => _run(() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (file == null) {
      if (mounted) setState(() => _message = 'Import cancelled; no archive was selected.');
      return;
    }
    final size = await file.length();
    if (size == null || size > 100 * 1024 * 1024) {
      throw const FormatException('Archive is too large or unreadable.');
    }
    final imported = await _store.importArchive(await file.readAsBytes());
    if (mounted) {
      setState(() => _message = imported == 0
        ? 'Archive verified. All photos were already present.'
        : '$imported photo record${imported == 1 ? '' : 's'} restored. Photos for other jobs remain in their own records.');
    }
  }, failureMessage: 'Import could not be completed. Check the archive and device storage. Some photos may have been restored; retry the same archive.');

  @override
  Widget build(BuildContext context) => PopScope(canPop: !_busy, child: AlertDialog(
    title: const Text('Local job photos'),
    content: SizedBox(
      width: 460,
      height: 320,
      child: Column(
        children: [
          const Text(
            'Photos are stored on this device only. The archive contains photos for all jobs in your current account and environment. Store it securely; import it on a device in the same environment to restore photos.',
          ),
          const SizedBox(height: 10),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _photos,
              builder: (context, snapshot) {
                if (snapshot.hasError) {
                  return Semantics(liveRegion: true, child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Text('Unable to load local photos. Check device storage and retry.'),
                    TextButton(onPressed: _busy ? null : () => setState(() => _photos = _store.list(widget.jobId)), child: const Text('Retry')),
                  ]));
                }
                if (!snapshot.hasData) return const LinearProgressIndicator();
                if (snapshot.data!.isEmpty) {
                  return const Text('No local photos for this job.');
                }
                return ListView(
                  shrinkWrap: true,
                  children: snapshot.data!
                      .map(
                        (photo) => ListTile(
                          title: Text(photo['capturedAt'] as String),
                          onTap: () async {
                            try {
                              final bytes = await _store.read(
                                photo['id'] as String,
                              );
                              if (!context.mounted) return;
                              await showDialog<void>(
                                context: context,
                                builder: (_) => AlertDialog(
                                  content: InteractiveViewer(
                                    child: Image.memory(bytes, errorBuilder: (_, __, ___) => const Text('This photo could not be displayed. Keep the device data and check the archive.')),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(context),
                                      child: const Text('Close'),
                                    ),
                                  ],
                                ),
                              );
                            } catch (_) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Unable to open this local photo. Check device storage and try again.',
                                    ),
                                  ),
                                );
                              }
                            }
                          },
                        ),
                      )
                      .toList(),
                );
              },
            ),
          ),
          if (_error != null)
            Semantics(liveRegion: true, child: Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )),
          if (_message != null)
            Semantics(liveRegion: true, child: Text(_message!, style: const TextStyle(color: Colors.black87))),
          if (_busy) Semantics(liveRegion: true, child: const Text('Working…')),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : _import,
        child: const Text('Import archive'),
      ),
      TextButton(
        onPressed: _busy ? null : _export,
        child: const Text('Export archive'),
      ),
      TextButton(
        onPressed: _busy ? null : _capture,
        child: const Text('Take photo'),
      ),
      FilledButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Done'),
      ),
    ],
  ));
}
