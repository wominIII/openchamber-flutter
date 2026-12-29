import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'motion.dart';

export 'motion.dart';
export 'model_icon.dart';

String tr(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

class OcColors {
  final Color bg, fg, muted, elevated, tile, edge, primary, onPrimary, hover;
  final Color success, error, warning;
  const OcColors(
    this.bg,
    this.fg,
    this.muted,
    this.elevated,
    this.tile,
    this.edge,
    this.primary,
    this.onPrimary,
    this.hover,
    this.success,
    this.error,
    this.warning,
  );

  static const dark = OcColors(
    Color(0xff120f0e),
    Color(0xffebe7dc),
    Color(0xff9a978d),
    Color(0xff1b1918),
    Color(0xff191514),
    Color(0xbf242323),
    Color(0xffda7c47),
    Color(0xff120f0e),
    Color(0x0fffffff),
    Color(0xff76ad4f),
    Color(0xffda5b4a),
    Color(0xffc67f13),
  );
  static const light = OcColors(
    Color(0xfffdfcfa),
    Color(0xff262521),
    Color(0xff696960),
    Color(0xfff3f2f0),
    Color(0xfff4f3f1),
    Color(0xbfe5e1de),
    Color(0xffb35017),
    Color(0xfffdfcfa),
    Color(0x0a000000),
    Color(0xff517734),
    Color(0xffb7493f),
    Color(0xff886914),
  );
}

OcColors oc(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? OcColors.dark
    : OcColors.light;

ThemeData ocTheme(Brightness brightness) {
  final p = brightness == Brightness.dark ? OcColors.dark : OcColors.light;
  final base = ThemeData(
    brightness: brightness,
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: p.primary,
      brightness: brightness,
      primary: p.primary,
      onPrimary: p.onPrimary,
      surface: p.bg,
      onSurface: p.fg,
      onSurfaceVariant: p.muted,
      error: p.error,
      outlineVariant: p.edge,
    ),
    scaffoldBackgroundColor: p.bg,
    canvasColor: p.bg,
    dividerColor: p.edge,
    iconTheme: IconThemeData(color: p.fg, size: 20),
    splashFactory: NoSplash.splashFactory,
  );
  const label = TextStyle(
    fontSize: 14,
    letterSpacing: 0,
    height: 1.43,
    fontWeight: FontWeight.w500,
  );
  final buttonShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(9),
  );
  return base.copyWith(
    textTheme: base.textTheme
        .apply(bodyColor: p.fg, displayColor: p.fg)
        .copyWith(
          bodyMedium: TextStyle(
            fontSize: 14,
            height: 1.43,
            letterSpacing: 0,
            color: p.fg,
          ),
          bodyLarge: TextStyle(
            fontSize: 16,
            height: 1.5,
            letterSpacing: 0,
            color: p.fg,
          ),
          labelLarge: label.copyWith(color: p.fg),
        ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(44, 36),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        backgroundColor: p.primary.withValues(alpha: .16),
        foregroundColor: p.primary,
        side: BorderSide(color: p.primary.withValues(alpha: .16)),
        disabledBackgroundColor: p.primary.withValues(alpha: .08),
        disabledForegroundColor: p.primary.withValues(alpha: .55),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        textStyle: label,
        shape: buttonShape,
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        foregroundColor: p.fg,
        textStyle: label,
        shape: buttonShape,
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.fg,
        shape: buttonShape,
        side: BorderSide(color: p.edge),
        textStyle: label,
      ),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: p.bg,
      surfaceTintColor: Colors.transparent,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.tile,
      hintStyle: TextStyle(color: p.muted, fontSize: 16),
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(9),
        borderSide: BorderSide(color: p.primary.withValues(alpha: .55)),
      ),
    ),
  );
}

class OcIcon extends StatelessWidget {
  const OcIcon(this.name, {super.key, this.size = 20, this.color});
  final String name;
  final double size;
  final Color? color;
  static Map<String, String> _icons = {};
  static const _invert = ColorFilter.matrix([
    -1,
    0,
    0,
    0,
    255,
    0,
    -1,
    0,
    0,
    255,
    0,
    0,
    -1,
    0,
    255,
    0,
    0,
    0,
    1,
    0,
  ]);
  static Future<void> load() async {
    if (_icons.isNotEmpty) return;
    final data = await rootBundle.loadString('assets/icons.json');
    _icons = (jsonDecode(data) as Map).cast<String, String>();
    final license = await rootBundle.loadString('assets/OpenChamber-LICENSE');
    LicenseRegistry.addLicense(() async* {
      yield LicenseEntryWithLineBreaks(['OpenChamber'], license);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (name.startsWith('model:')) {
      return SvgPicture.asset(
        'assets/models/${name.substring(6)}.svg',
        width: size,
        height: size,
        excludeFromSemantics: true,
        colorFilter: ColorFilter.mode(color ?? oc(context).fg, BlendMode.srcIn),
      );
    }
    if (name.startsWith('provider:')) {
      return SvgPicture.asset(
        'assets/provider-logos/${name.substring(9)}.svg',
        width: size,
        height: size,
        excludeFromSemantics: true,
        colorFilter: Theme.of(context).brightness == Brightness.dark
            ? _invert
            : null,
      );
    }
    final path = _icons[name] ?? _icons['more'];
    if (path == null) return SizedBox.square(dimension: size);
    return SvgPicture.string(
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">$path</svg>',
      width: size,
      height: size,
      excludeFromSemantics: true,
      colorFilter: ColorFilter.mode(
        color ?? IconTheme.of(context).color ?? oc(context).fg,
        BlendMode.srcIn,
      ),
    );
  }
}

class OcButton extends StatelessWidget {
  const OcButton(
    this.icon,
    this.label,
    this.onTap, {
    super.key,
    this.size = 40,
    this.iconSize = 20,
    this.color,
  });
  final String icon, label;
  final VoidCallback? onTap;
  final double size, iconSize;
  final Color? color;
  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: true,
    enabled: onTap != null,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: MotionPress(
        enabled: onTap != null,
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: OcIcon(icon, size: iconSize, color: color ?? oc(context).fg),
          ),
        ),
      ),
    ),
  );
}

const slideCurve = Cubic(.22, 1, .36, 1);

/// One clock controls all three stacked faces. A repaint doesn't rebuild the page.
class OcLogo extends StatefulWidget {
  const OcLogo({super.key, this.size = 70, this.animated = false, this.color});
  final double size;
  final bool animated;
  final Color? color;
  @override
  State<OcLogo> createState() => _LogoState();
}

class _LogoState extends State<OcLogo> with SingleTickerProviderStateMixin {
  late final _cycle = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 3),
  );
  void _update() {
    if (widget.animated && !MediaQuery.disableAnimationsOf(context)) {
      if (!_cycle.isAnimating) _cycle.repeat();
    } else {
      _cycle.stop();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _update();
  }

  @override
  void didUpdateWidget(OcLogo oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  @override
  void dispose() {
    _cycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'OpenChamber',
    image: true,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.size),
        painter: _LogoPainter(
          widget.color ?? oc(context).fg,
          _cycle.isAnimating ? _cycle : null,
        ),
      ),
    ),
  );
}

// Original geometry from openChamberLogoArt.ts, in its [-50,50] view box.
class _LogoPainter extends CustomPainter {
  _LogoPainter(this.color, this.cycle) : super(repaint: cycle);
  final Color color;
  final Animation<double>? cycle;
  static Path diamond(double w, double h) => Path()
    ..moveTo(0, -24 - h)
    ..lineTo(w, -24)
    ..lineTo(0, -24 + h)
    ..lineTo(-w, -24)
    ..close();
  static final roof = diamond(41.568, 24);
  static final tiers = [
    diamond(33.254, 19.2),
    diamond(24.109, 13.92),
    diamond(14.964, 8.64),
  ];
  static final left = Path()
    ..moveTo(-41.568, -24)
    ..lineTo(-41.568, 24)
    ..lineTo(0, 0)
    ..close();
  static final right = Path()
    ..moveTo(41.568, -24)
    ..lineTo(0, 0)
    ..lineTo(41.568, 24)
    ..close();
  static final shell = Path()
    ..addPath(roof, Offset.zero)
    ..moveTo(-41.568, -24)
    ..lineTo(-41.568, 24)
    ..lineTo(0, 48)
    ..lineTo(41.568, 24)
    ..lineTo(41.568, -24)
    ..moveTo(0, 0)
    ..lineTo(0, 48);
  Color ink(double alpha) => color.withValues(alpha: alpha);
  late final wall1 = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(-42, -20),
      const Offset(-2, 12),
      [ink(.025), ink(.143), ink(.198)],
      [0, .72, 1],
    );
  late final wall2 = Paint()
    ..shader = ui.Gradient.linear(
      const Offset(40, 3),
      const Offset(3, -16),
      [ink(.071), ink(.174), ink(.223)],
      [0, .68, 1],
    );
  late final outline = Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2.2
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  final fill = Paint();
  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(size.shortestSide / 100);
    canvas.drawPath(left, wall1);
    canvas.drawPath(right, wall2);
    canvas.drawPath(roof, fill..color = ink(.08));
    const rest = [.12, .15, .38],
        lit = [.55, .48, .85],
        still = [.22, .27, .85];
    final step = (cycle?.value ?? 0) * 3;
    final active = step.floor() % 3;
    // Reach each original tier on the second, with continuous light in between.
    final fade = Curves.easeInOutSine.transform(step % 1);
    for (int i = 0; i < 3; i++) {
      final power = i == active
          ? 1 - fade
          : i == (active + 1) % 3
          ? fade
          : 0.0;
      final alpha = cycle == null
          ? still[i]
          : rest[i] + power * (lit[i] - rest[i]);
      canvas.drawPath(tiers[i], fill..color = ink(alpha));
    }
    canvas.drawPath(shell, outline);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter old) =>
      old.color != color || old.cycle != cycle;
}
