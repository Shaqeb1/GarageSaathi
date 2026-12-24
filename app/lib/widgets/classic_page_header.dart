import 'package:material_ui/material_ui.dart';

import '../core/theme/classic_theme.dart';

/// Shared responsive page heading for the Classic Automotive design system.
///
/// On phone widths, actions move below the title so a long localized heading
/// never has to compete with a button in the same row.
class ClassicPageHeader extends StatelessWidget {
  const ClassicPageHeader({
    super.key,
    required this.title,
    required this.area,
    this.eyebrow,
    this.subtitle,
    this.action,
    this.bottomSpacing = 16,
  });

  final String title;
  final ClassicArea area;
  final String? eyebrow;
  final String? subtitle;
  final Widget? action;
  final double bottomSpacing;

  @override
  Widget build(BuildContext context) {
    final style = ClassicAreaStyle.forArea(area);
    return LayoutBuilder(builder: (context, constraints) {
      final compact = constraints.maxWidth < 560;
      final button = action;
      final iconAction = button is IconButton || (button is PopupMenuButton && button.child == null);
      final stackAction = compact &&
          (!iconAction ||
              constraints.maxWidth < 300 ||
              MediaQuery.textScalerOf(context).scale(16) > 20);
      final heading = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (eyebrow != null) ...[
            Text(
              eyebrow!,
              style: TextStyle(
                color: style.accent,
                fontSize: 13,
                fontWeight: FontWeight.w700,
                letterSpacing: .2,
              ),
            ),
            const SizedBox(height: 4),
          ],
          Text(
            title,
            style: TextStyle(
              color: ClassicColors.ink,
              fontSize: compact ? 28 : 34,
              height: 1.08,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      );

      return Padding(
        padding: EdgeInsets.only(bottom: bottomSpacing),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (stackAction || action == null)
              heading
            else
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [Expanded(child: heading), const SizedBox(width: 12), action!],
              ),
            if (subtitle != null) ...[
              const SizedBox(height: 8),
              Text(
                subtitle!,
                style: const TextStyle(
                  color: ClassicColors.muted,
                  fontSize: 15,
                  height: 1.35,
                ),
              ),
            ],
            if (stackAction && action != null) ...[
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerLeft, child: action!),
            ],
          ],
        ),
      );
    });
  }
}

/// Reusable card surface for section content and summary panels.
class ClassicSectionCard extends StatelessWidget {
  const ClassicSectionCard({
    super.key,
    required this.child,
    this.area,
    this.tinted = false,
    this.padding = const EdgeInsets.all(16),
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final ClassicArea? area;
  final bool tinted;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final style = area == null ? null : ClassicAreaStyle.forArea(area!);
    return Card(
      margin: margin,
      color: tinted ? style?.tint ?? ClassicColors.softGray : ClassicColors.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(ClassicRadii.card),
        side: BorderSide(
          color: tinted ? style?.accent ?? ClassicColors.line : ClassicColors.line,
          width: tinted ? 1.2 : 1,
        ),
      ),
      child: Padding(padding: padding, child: child),
    );
  }
}
