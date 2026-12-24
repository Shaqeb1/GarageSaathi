import 'package:material_ui/material_ui.dart';

import '../core/theme/classic_theme.dart';

/// Shows a right-aligned drawer sheet (`474px`) on desktop/tablet (`>= 760dp`)
/// matching `design/styles.css`, and a rounded bottom sheet on mobile (`< 760dp`).
Future<T?> showResponsiveSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool dismissible = true,
}) {
  final isWide = MediaQuery.sizeOf(context).width >= 760;
  final duration = ClassicMotion.effective(context, ClassicMotion.panel);
  final openerFocus = FocusManager.instance.primaryFocus;

  if (!isWide) {
    return _restoreOpenerFocus(
      showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        useRootNavigator: true,
        isDismissible: dismissible,
        enableDrag: dismissible,
        useSafeArea: true,
        backgroundColor: ClassicColors.surface,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(ClassicRadii.sheet),
          ),
        ),
        sheetAnimationStyle: AnimationStyle(
          duration: duration,
          reverseDuration: duration,
          curve: ClassicMotion.easePanel,
          reverseCurve: ClassicMotion.easePanel,
        ),
        builder: builder,
      ),
      openerFocus,
    );
  }

  return _restoreOpenerFocus(
    showGeneralDialog<T>(
      context: context,
      barrierDismissible: dismissible,
      barrierLabel: 'Close sheet',
      barrierColor: const Color(0x6B102534),
      transitionDuration: duration,
      pageBuilder: (ctx, _, __) => Align(
        alignment: Alignment.centerRight,
        child: Material(
          color: ClassicColors.surface,
          elevation: 16,
          child: Container(
            width: 474,
            height: double.infinity,
            decoration: const BoxDecoration(
              border: Border(left: BorderSide(color: ClassicColors.line)),
            ),
            child: SafeArea(child: builder(ctx)),
          ),
        ),
      ),
      transitionBuilder: (ctx, animation, _, child) {
        if (duration == Duration.zero) return child;
        final offset = Tween<Offset>(
          begin: const Offset(0.06, 0),
          end: Offset.zero,
        ).animate(
          CurvedAnimation(parent: animation, curve: ClassicMotion.easePanel),
        );
        return SlideTransition(
          position: offset,
          child: FadeTransition(opacity: animation, child: child),
        );
      },
    ),
    openerFocus,
  );
}

Future<T?> _restoreOpenerFocus<T>(
  Future<T?> route,
  FocusNode? openerFocus,
) async {
  try {
    return await route;
  } finally {
    if (openerFocus != null &&
        openerFocus.context != null &&
        openerFocus.canRequestFocus) {
      openerFocus.requestFocus();
    }
  }
}
