import 'package:material_ui/material_ui.dart';

import '../core/theme/classic_theme.dart';
import '../data/api_client.dart';

/// The body and any recovery action get the full available width on phones.
class ClassicStateCard extends StatelessWidget {
  const ClassicStateCard({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.area = ClassicArea.customers,
    this.action,
    this.isError = false,
  });

  factory ClassicStateCard.loadFailure({
    required Object error,
    required String title,
    required VoidCallback? onRetry,
    ClassicArea area = ClassicArea.customers,
    bool stale = false,
  }) {
    final apiError = error is ApiException ? error : null;
    final unsupported = apiError?.isUnsupported == true;
    final denied = apiError?.isPermissionError == true;
    final message = unsupported
        ? 'This workspace does not support this feature.'
        : denied
            ? 'Check the selected branch and your access to it.'
            : apiError?.isNetworkError == true
                ? 'Check your connection and try again.'
                : apiError?.message ?? 'Refresh to try again.';

    return ClassicStateCard(
      area: area,
      icon: denied
          ? Icons.lock_outline
          : unsupported
              ? Icons.info_outline
              : stale
                  ? Icons.warning_amber_rounded
                  : Icons.error_outline,
      title: title,
      message: message,
      isError: true,
      action: unsupported || denied
          ? null
          : OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Retry'),
            ),
    );
  }

  final IconData icon;
  final String title;
  final String message;
  final ClassicArea area;
  final Widget? action;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final style = ClassicAreaStyle.forArea(area);
    final accent = isError ? ClassicColors.danger : style.accent;
    return Semantics(
      liveRegion: true,
      child: Card(
        color: isError ? ClassicColors.dangerPale : style.tint,
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 22, color: accent),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(title,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: accent)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(message, style: const TextStyle(color: ClassicColors.ink, height: 1.4)),
              if (action != null) ...[const SizedBox(height: 12), action!],
            ],
          ),
        ),
      ),
    );
  }
}
