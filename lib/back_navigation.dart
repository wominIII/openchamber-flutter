import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// The previous screen often has exactly the same background as the current
// screen. Keep their edges distinct without shifting any layout or hit targets.
Widget _previewEdge(
  BuildContext context,
  double progress,
  double radius,
  Widget child,
) {
  final ink = Theme.of(context).colorScheme.onSurface;
  return DecoratedBox(
    position: DecorationPosition.foreground,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(radius * progress),
      border: Border.all(
        color: ink.withValues(alpha: progress * .25),
        width: 1,
      ),
    ),
    child: child,
  );
}

/// Keep the existing entrance and button transitions. During an Android back
/// gesture Flutter owns the route animation, including cancellation and commit.
class OcPageRoute extends PageRouteBuilder<void> {
  OcPageRoute({
    required super.pageBuilder,
    required super.transitionsBuilder,
    required super.transitionDuration,
    required super.reverseTransitionDuration,
  });

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return ValueListenableBuilder<bool>(
      valueListenable: navigator!.userGestureInProgressNotifier,
      child: child,
      builder: (context, dragging, page) {
        final transition = const PredictiveBackPageTransitionsBuilder()
            .buildTransitions(
              this,
              context,
              dragging ? animation : kAlwaysCompleteAnimation,
              kAlwaysDismissedAnimation,
              dragging
                  ? AnimatedBuilder(
                      animation: animation,
                      child: page,
                      builder: (context, child) => _previewEdge(
                        context,
                        1 - animation.value,
                        32,
                        child!,
                      ),
                    )
                  : transitionsBuilder(
                      context,
                      animation,
                      secondaryAnimation,
                      page!,
                    ),
            );
        return AnimatedBuilder(
          animation: dragging ? animation : kAlwaysCompleteAnimation,
          child: transition,
          builder: (context, child) {
            final t = dragging ? animation.value : 1.0;
            return ColoredBox(
              color: Colors.black.withValues(alpha: 1.6 * t * (1 - t)),
              child: child,
            );
          },
        );
      },
    );
  }
}

/// The pane always goes back to its own edge. Flutter's standard predictive
/// page transition follows the initiating finger and fades on commit instead.
class PanelRoute extends PageRouteBuilder<void> {
  PanelRoute({
    required this.fromLeft,
    required super.pageBuilder,
    required super.transitionDuration,
    required super.reverseTransitionDuration,
  });

  final bool fromLeft;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _PanelGesture(route: this, child: child);

  // The default commit restarts the controller at 1 for a separate fade.
  // Keep the actual route at the drag position until it reaches its endpoint.
  void settle({required bool commit}) {
    final nav = navigator!;
    final motion = controller!;
    if (isCurrent && commit && popDisposition == RoutePopDisposition.pop) {
      nav.pop();
      motion.animateBack(
        0,
        duration: Duration(milliseconds: (110 + 160 * motion.value).round()),
        curve: Curves.easeOutCubic,
      );
    } else {
      motion.animateTo(
        1,
        duration: const Duration(milliseconds: 195),
        curve: Curves.easeOutCubic,
      );
    }
    if (!motion.isAnimating) {
      nav.didStopUserGesture();
      return;
    }
    void finish(AnimationStatus status) {
      motion.removeStatusListener(finish);
      nav.didStopUserGesture();
    }

    motion.addStatusListener(finish);
  }
}

class _PanelGesture extends StatefulWidget {
  const _PanelGesture({required this.route, required this.child});
  final PanelRoute route;
  final Widget child;

  @override
  State<_PanelGesture> createState() => _PanelGestureState();
}

class _PanelGestureState extends State<_PanelGesture>
    with WidgetsBindingObserver {
  PanelRoute get route => widget.route;
  PointerDownEvent? _down;
  bool _system = false, _dragging = false;
  bool get _canStart =>
      route.isCurrent && !route.popGestureInProgress && route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_dragging) {
      final nav = route.navigator;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (nav != null && nav.mounted) nav.didStopUserGesture();
      });
    }
    super.dispose();
  }

  void _seek(double distance) {
    if (!_dragging) {
      if (!_canStart || MediaQuery.disableAnimationsOf(context)) return;
      _dragging = true;
      route.handleStartBackGesture(progress: 1);
    }
    // Keep some of the panel visible even at the system's progress limit.
    route.handleUpdateBackGestureProgress(
      progress: 1 - distance.clamp(0.0, .9),
    );
  }

  void _end(bool commit) {
    _system = false;
    if (!_dragging) {
      if (commit && route.isCurrent) route.navigator!.maybePop();
      return;
    }
    _dragging = false;
    route.settle(commit: commit);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    if (!_dragging && !_canStart) return false;
    // Android may take the pointer after ACTION_DOWN. Only the OS can
    // commit or cancel once it starts dispatching BackEvent progress.
    _down = null;
    _system = true;
    if (event.progress > 0) _seek(event.progress * .82);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (_system && (_dragging || event.progress > 0)) {
      _seek(event.progress * .82);
    }
  }

  @override
  void handleCancelBackGesture() {
    if (_system) _end(false);
  }

  @override
  void handleCommitBackGesture() {
    if (_system) _end(true);
  }

  // On older systems or just inside the OS gesture area, ordinary Flutter
  // pointer events should still preview the same page before finger-up.
  void _startPointer(PointerDownEvent event) {
    if (_system || _down != null || !_canStart) return;
    final x = event.position.dx;
    final width = MediaQuery.sizeOf(context).width;
    if (x <= 28 || x >= width - 28) _down = event;
  }

  double _travel(Offset point) =>
      (point.dx - _down!.position.dx) * (_down!.position.dx <= 28 ? 1 : -1);

  void _movePointer(PointerMoveEvent event) {
    if (_down?.pointer != event.pointer) return;
    final dx = _travel(event.position);
    if (!_dragging) {
      final dy = (event.position.dy - _down!.position.dy).abs();
      if (dy > 10 && dy > dx * .7) {
        _down = null;
        return;
      }
      if (dx <= 12) return;
    }
    _seek((dx - 12) / MediaQuery.sizeOf(context).width);
  }

  void _cancelPointer(PointerCancelEvent event) {
    if (_down?.pointer != event.pointer) return;
    _down = null;
    // Android can cancel a touch immediately before onBackStarted. Let the
    // OS take over that frame without first triggering the spring back.
    if (!_dragging) return;
    WidgetsBinding.instance.scheduleFrameCallback((_) {
      if (mounted && _dragging && !_system) _end(false);
    });
  }

  void _finishPointer(PointerUpEvent event) {
    if (_down?.pointer != event.pointer) return;
    final dx = _travel(event.position);
    final dy = (event.position.dy - _down!.position.dy).abs();
    _down = null;
    _end(dx > 56 && (_dragging || dy < dx * .7));
  }

  @override
  Widget build(BuildContext context) {
    final animation = route.animation!;
    final sign = route.fromLeft ? -1.0 : 1.0;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final surface = Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _startPointer,
      onPointerMove: _movePointer,
      onPointerUp: _finishPointer,
      onPointerCancel: _cancelPointer,
      child: RepaintBoundary(child: widget.child),
    );
    if (reduced) return surface;
    return AnimatedBuilder(
      animation: animation,
      child: surface,
      builder: (context, child) {
        final t = route.popGestureInProgress
            ? animation.value
            : Curves.easeInOutCubicEmphasized.transform(animation.value);
        final lift = math.sin(t * math.pi);
        return Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: Colors.black.withValues(alpha: .25 * t)),
            FractionalTranslation(
              translation: Offset(sign * (1 - t), 0),
              child: Transform.scale(
                scale: 1 - .05 * lift,
                alignment: Alignment(-sign, 0),
                child: PhysicalModel(
                  color: Theme.of(context).scaffoldBackgroundColor,
                  borderRadius: BorderRadius.circular(26 * lift),
                  elevation: 16 * lift,
                  clipBehavior: Clip.antiAlias,
                  child: child,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Move the sheet's surface with its contents, leaving the modal barrier in place.
Future<T?> showBackSheet<T>({
  required BuildContext context,
  required Color backgroundColor,
  required WidgetBuilder builder,
  bool useSafeArea = false,
  bool isScrollControlled = false,
  BoxConstraints? constraints,
  ShapeBorder? shape,
  Color? barrierColor,
  AnimationStyle? sheetAnimationStyle,
}) => showModalBottomSheet<T>(
  context: context,
  useSafeArea: useSafeArea,
  isScrollControlled: isScrollControlled,
  backgroundColor: Colors.transparent,
  elevation: 0,
  barrierColor: barrierColor,
  constraints: constraints,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : sheetAnimationStyle,
  builder: (context) => BackPreview.sheet(
    child: Material(
      color: backgroundColor,
      shape:
          shape ??
          Theme.of(context).bottomSheetTheme.shape ??
          const RoundedRectangleBorder(
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
      clipBehavior: Clip.antiAlias,
      child: builder(context),
    ),
  ),
);

/// Bottom sheets and inline details have no MaterialPageRoute transition.
/// Preview only the top, active layer and leave its data intact until commit.
class BackPreview extends StatefulWidget {
  const BackPreview.sheet({super.key, required this.child})
    : active = true,
      onBack = null,
      behind = null;

  const BackPreview.detail({
    super.key,
    required this.active,
    required this.onBack,
    required this.child,
    this.behind,
  });

  final Widget child;
  final bool active;
  final VoidCallback? onBack;
  final WidgetBuilder? behind;

  @override
  State<BackPreview> createState() => _BackPreviewState();
}

class _BackPreviewState extends State<BackPreview>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _progress = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 185),
  );
  ModalRoute<dynamic>? _route;
  bool _active = false, _tracking = false;
  double _direction = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progress.dispose();
    super.dispose();
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent event) {
    final route = _route;
    if (!mounted ||
        !_active ||
        event.isButtonEvent ||
        route == null ||
        !route.isCurrent ||
        route.animation?.isCompleted != true ||
        route.popGestureInProgress ||
        MediaQuery.disableAnimationsOf(context) ||
        (widget.onBack == null && !route.popGestureEnabled)) {
      return false;
    }
    _direction = event.swipeEdge == SwipeEdge.left ? 1 : -1;
    _tracking = true;
    _progress.value = event.progress;
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent event) {
    if (mounted && _tracking) _progress.value = event.progress;
  }

  @override
  void handleCancelBackGesture() {
    if (!mounted || !_tracking) return;
    _tracking = false;
    _progress.animateBack(0, curve: Curves.easeOutCubic);
  }

  @override
  void handleCommitBackGesture() {
    if (!mounted || !_tracking) return;
    _tracking = false;
    if (_active && _route?.isCurrent == true) {
      if (widget.onBack == null) {
        Navigator.of(context).maybePop();
        return;
      }
      widget.onBack!();
    }
    _progress.animateBack(0, curve: Curves.easeOutCubic);
  }

  @override
  Widget build(BuildContext context) {
    _route = ModalRoute.of(context);
    final sheet = widget.onBack == null;
    _active =
        widget.active &&
        TickerMode.valuesOf(context).enabled &&
        _route?.isFirst == false;
    if (!_active && _tracking) {
      _tracking = false;
      _progress.animateBack(0, curve: Curves.easeOutCubic);
    }
    final previous = widget.behind == null
        ? null
        : ExcludeSemantics(
            child: ExcludeFocus(
              child: IgnorePointer(child: Builder(builder: widget.behind!)),
            ),
          );
    final surface = AnimatedBuilder(
      animation: _progress,
      child: widget.child,
      builder: (context, child) {
        final t = _active || sheet ? _progress.value : 0.0;
        final page = FractionalTranslation(
          translation: sheet
              ? Offset(0, .15 * t)
              : Offset(.095 * _direction * t, 0),
          child: Transform.scale(
            scale: 1 - (sheet ? .055 : .09) * t,
            alignment: sheet ? Alignment.bottomCenter : Alignment.center,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24 * t),
              child: sheet ? child : _previewEdge(context, t, 24, child!),
            ),
          ),
        );
        if (sheet) return page;
        return Stack(
          fit: StackFit.expand,
          children: [
            if (t > 0 && previous != null) previous,
            if (t > 0)
              ColoredBox(color: Colors.black.withValues(alpha: .45 * t)),
            page,
          ],
        );
      },
    );
    if (sheet) return surface;
    return PopScope<Object?>(
      canPop: !_active,
      onPopInvokedWithResult: (popped, _) {
        if (!popped && _active) widget.onBack!();
      },
      child: surface,
    );
  }
}
