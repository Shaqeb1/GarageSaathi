import 'package:material_ui/material_ui.dart';

class ClassicColors {
  ClassicColors._();

  static const Color navy = Color(0xFF103C39);
  static const Color navyDeep = Color(0xFF092C2C);
  static const Color canvas = Color(0xFFF5F8F7);
  static const Color mint = Color(0xFFB5F3CD);
  static const LinearGradient heroGradient = LinearGradient(
    colors: [Color(0xFF103B38), Color(0xFF09695B)],
    begin: Alignment.bottomLeft, end: Alignment.topRight,
  );
  static const Color paper = Color(0xFFFFFFFF);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color ink = Color(0xFF152F31);
  static const Color muted = Color(0xFF536768);
  static const Color line = Color(0xFFDDE6E3);
  static const Color controlLine = Color(0xFF849795);
  static const Color copper = Color(0xFF1F1F1F);
  static const Color copperDeep = Color(0xFF171717);
  static const Color teal = Color(0xFF00605C);
  static const Color tealPale = Color(0xFFE0F3EF);
  static const Color green = Color(0xFF235D43);
  static const Color greenPale = Color(0xFFE5F2E9);
  static const Color amber = Color(0xFF6B480B);
  static const Color amberPale = Color(0xFFFBF0DB);
  static const Color danger = Color(0xFFAE3828);
  static const Color dangerPale = Color(0xFFF7EDED);
  static const Color blue = Color(0xFF1C4A83);
  static const Color bluePale = Color(0xFFEAF2FF);
  static const Color steel = Color(0xFF40536A);
  static const Color steelPale = Color(0xFFE9EFF5);
  static const Color sidebarFocus = Color(0xFFFFFFFF);
  static const Color sidebarActiveBg = Color(0xFF235650);
  static const Color sidebarText = Color(0xFFD2E4DF);
  static const Color cream = Color(0xFFF6F7ED);
  static const Color blush = Color(0xFFF7EDED);
  static const Color softGray = Color(0xFFF0F5F3);

  // Module colors stay independent from status colors. A section keeps its
  // identity while its badges continue to describe record state.
  static const Color jobsAccent = Color(0xFF04675D);
  static const Color jobsTint = Color(0xFFDCF3EA);
  static const Color washAccent = Color(0xFF00605C);
  static const Color washTint = Color(0xFFE0F3EF);
  static const Color stockAccent = Color(0xFF744B09);
  static const Color stockTint = Color(0xFFFAEED8);
  static const Color customerAccent = Color(0xFF563780);
  static const Color customerTint = Color(0xFFF1EAF9);
  static const Color financeAccent = Color(0xFF24563A);
  static const Color financeTint = Color(0xFFE6F3E9);
  static const Color staffAccent = Color(0xFF743653);
  static const Color staffTint = Color(0xFFF6E9EF);
  static const Color utilityAccent = Color(0xFF40536A);
  static const Color utilityTint = Color(0xFFE9EFF5);
}

enum ClassicArea {
  today,
  jobs,
  operations,
  wash,
  stock,
  customers,
  finance,
  staff,
  utility,
}

class ClassicAreaStyle {
  const ClassicAreaStyle({required this.accent, required this.tint});

  final Color accent;
  final Color tint;

  static ClassicAreaStyle forArea(ClassicArea area) => switch (area) {
        ClassicArea.today => const ClassicAreaStyle(
            accent: ClassicColors.utilityAccent,
            tint: ClassicColors.cream,
          ),
        ClassicArea.jobs => const ClassicAreaStyle(
            accent: ClassicColors.jobsAccent,
            tint: ClassicColors.jobsTint,
          ),
        ClassicArea.operations || ClassicArea.wash => const ClassicAreaStyle(
            accent: ClassicColors.washAccent,
            tint: ClassicColors.washTint,
          ),
        ClassicArea.stock => const ClassicAreaStyle(
            accent: ClassicColors.stockAccent,
            tint: ClassicColors.stockTint,
          ),
        ClassicArea.customers => const ClassicAreaStyle(
            accent: ClassicColors.customerAccent,
            tint: ClassicColors.customerTint,
          ),
        ClassicArea.finance => const ClassicAreaStyle(
            accent: ClassicColors.financeAccent,
            tint: ClassicColors.financeTint,
          ),
        ClassicArea.staff => const ClassicAreaStyle(
            accent: ClassicColors.staffAccent,
            tint: ClassicColors.staffTint,
          ),
        ClassicArea.utility => const ClassicAreaStyle(
            accent: ClassicColors.utilityAccent,
            tint: ClassicColors.utilityTint,
          ),
      };
}

ClassicArea classicAreaForPath(String path) => switch (path) {
      '/jobs' => ClassicArea.jobs,
      '/wash' || '/wash-catalog' => ClassicArea.wash,
      '/stock' || '/suppliers' || '/tools' => ClassicArea.stock,
      '/customers' || '/followups' || '/appointments' ||
      '/deferred-work' || '/customer-duplicates' =>
        ClassicArea.customers,
      '/cash' || '/counter-sale' || '/reports' => ClassicArea.finance,
      '/staff' || '/staff-leave' => ClassicArea.staff,
      '/today' => ClassicArea.today,
      _ => ClassicArea.utility,
    };

class ClassicSpacing {
  ClassicSpacing._();

  static EdgeInsets page(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final gutter = width < 360 ? 12.0 : width < 760 ? 16.0 : 24.0;
    return EdgeInsets.fromLTRB(gutter, width < 760 ? 16 : 24, gutter, 32);
  }

  static const double s1 = 4;
  static const double s2 = 8;
  static const double s3 = 12;
  static const double s4 = 16;
  static const double s5 = 20;
  static const double s6 = 24;
  static const double s8 = 32;
  static const double s10 = 40;
}

class ClassicRadii {
  ClassicRadii._();

  static const double control = 14;
  static const double card = 22;
  static const double sheet = 24;
}

class ClassicMotion {
  ClassicMotion._();

  static const Duration press = Duration(milliseconds: 100);
  static const Duration feedback = Duration(milliseconds: 160);
  static const Duration selection = Duration(milliseconds: 180);
  static const Duration reveal = Duration(milliseconds: 360);
  static const Duration page = Duration(milliseconds: 260);
  static const Duration panel = Duration(milliseconds: 280);

  static const Curve easeOut = Cubic(0.2, 0.8, 0.2, 1.0);
  static const Curve easePanel = Cubic(0.19, 0.83, 0.28, 1.0);

  /// Returns the shared chip animation timings for this motion preference.
  ///
  /// Flutter exposes chip animation timing on each chip widget rather than on
  /// ChipThemeData, so app chip call sites should pass this style explicitly.
  static ChipAnimationStyle chipAnimationStyle(BuildContext context) {
    final selection = effective(context, ClassicMotion.selection);
    final feedback = effective(context, ClassicMotion.feedback);
    return ChipAnimationStyle(
      enableAnimation: AnimationStyle(
        duration: feedback,
        reverseDuration: feedback,
      ),
      selectAnimation: AnimationStyle(
        duration: selection,
        reverseDuration: selection,
      ),
      avatarDrawerAnimation: AnimationStyle(
        duration: feedback,
        reverseDuration: feedback,
      ),
      deleteDrawerAnimation: AnimationStyle(
        duration: feedback,
        reverseDuration: feedback,
      ),
    );
  }

  static Duration effective(BuildContext context, Duration duration) {
    return MediaQuery.disableAnimationsOf(context) ? Duration.zero : duration;
  }
}

enum StatusTone { steel, blue, amber, green, red, teal }

class StatusStyle {
  const StatusStyle({required this.background, required this.foreground});

  final Color background;
  final Color foreground;

  static StatusStyle forTone(StatusTone tone) => switch (tone) {
        StatusTone.steel => const StatusStyle(
            background: ClassicColors.steelPale,
            foreground: ClassicColors.steel,
          ),
        StatusTone.blue => const StatusStyle(
            background: ClassicColors.bluePale,
            foreground: ClassicColors.blue,
          ),
        StatusTone.amber => const StatusStyle(
            background: ClassicColors.amberPale,
            foreground: ClassicColors.amber,
          ),
        StatusTone.green => const StatusStyle(
            background: ClassicColors.greenPale,
            foreground: ClassicColors.green,
          ),
        StatusTone.red => const StatusStyle(
            background: ClassicColors.dangerPale,
            foreground: ClassicColors.danger,
          ),
        StatusTone.teal => const StatusStyle(
            background: ClassicColors.tealPale,
            foreground: ClassicColors.teal,
          ),
      };
}

class ClassicTheme {
  ClassicTheme._();

  static ThemeData build({bool reduceMotion = false}) {
    const colorScheme = ColorScheme.light(
      primary: ClassicColors.jobsAccent,
      onPrimary: Colors.white,
      secondary: ClassicColors.washAccent,
      onSecondary: Colors.white,
      surface: ClassicColors.surface,
      onSurface: ClassicColors.ink,
      error: ClassicColors.danger,
      onError: Colors.white,
      outline: ClassicColors.controlLine,
      outlineVariant: ClassicColors.line,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: ClassicColors.canvas,
      fontFamily: 'Inter',
      fontFamilyFallback: const ['Inter'],
      dividerColor: ClassicColors.line,
      // General Sans follows the supplied reference; Inter remains bundled as
      // the Latin fallback while the platform provides Devanagari glyphs.
      // These shared focus/hover colors support keyboard and switch navigation.
      focusColor: const Color(0x30109F84),
      hoverColor: const Color(0x150D796A),
      splashColor: const Color(0x22109F84),
      visualDensity: VisualDensity.standard,
      cardTheme: CardThemeData(
        color: ClassicColors.surface,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(ClassicRadii.card),
          side: const BorderSide(color: ClassicColors.line),
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        expansionAnimationStyle: AnimationStyle(
          duration: reduceMotion ? Duration.zero : ClassicMotion.feedback,
          reverseDuration: reduceMotion ? Duration.zero : ClassicMotion.feedback,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          animationDuration:
              reduceMotion ? Duration.zero : ClassicMotion.selection,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          animationDuration: reduceMotion ? Duration.zero : ClassicMotion.feedback,
          backgroundColor: ClassicColors.jobsAccent,
          foregroundColor: Colors.white,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ClassicRadii.control),
          ),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700, fontSize: 14),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          animationDuration: reduceMotion ? Duration.zero : ClassicMotion.feedback,
          foregroundColor: ClassicColors.ink,
          backgroundColor: ClassicColors.surface,
          minimumSize: const Size(48, 48),
          side: const BorderSide(color: ClassicColors.line),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(ClassicRadii.control),
          ),
          textStyle: const TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w600, fontSize: 14),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ClassicColors.surface,
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ClassicRadii.control),
          borderSide: const BorderSide(color: ClassicColors.controlLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ClassicRadii.control),
          borderSide: const BorderSide(color: ClassicColors.controlLine),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ClassicRadii.control),
          borderSide: const BorderSide(color: ClassicColors.jobsAccent, width: 2),
        ),
      ),
    );
  }

  /// Applies system motion preferences to controls that use ThemeData timing.
  ///
  /// ThemeData is created before a MaterialApp has a BuildContext, so its
  /// button styles cannot call [ClassicMotion.effective] directly. MaterialApp
  /// uses this builder below MediaQuery; rebuilding it when the platform
  /// preference changes updates button state animations alongside the
  /// context-aware transitions elsewhere in the app.
  static Widget motionAwareBuilder(BuildContext context, Widget? child) {
    return Theme(
      data: build(reduceMotion: MediaQuery.disableAnimationsOf(context)),
      child: child ?? const SizedBox.shrink(),
    );
  }
}
