import 'package:material_ui/material_ui.dart';

class ClassicBrandMark extends StatelessWidget {
  const ClassicBrandMark({
    super.key,
    required this.textColor,
    this.compact = false,
  });

  final Color textColor;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Classic Automotive',
      child: Image.asset(
        'assets/images/classic-automotive-logo-new.png',
        width: compact ? 112 : 160,
        height: compact ? 40 : 58,
        fit: BoxFit.contain,
        alignment: Alignment.centerLeft,
        color: textColor,
        colorBlendMode: BlendMode.srcIn,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => Text(
          'CLASSIC AUTOMOTIVE',
          style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}
