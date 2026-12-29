import 'package:flutter/material.dart';

const ocEase = Cubic(.22, .8, .25, 1);
Duration motionTime(BuildContext context, [int ms = 230]) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : Duration(milliseconds: ms);

/// Let the gesture recognizer keep its full hit box during the spring.
class MotionPress extends StatefulWidget {
  const MotionPress({
    super.key,
    required this.child,
    this.depth = .14,
    this.enabled = true,
  });
  final Widget child;
  final double depth;
  final bool enabled;

  @override
  State<MotionPress> createState() => _MotionPressState();
}

class _MotionPressState extends State<MotionPress>
    with SingleTickerProviderStateMixin {
  late final _spring = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 345),
  );
  PointerDownEvent? _down;

  void _release(PointerEvent event) {
    if (event.pointer != _down?.pointer) return;
    _down = null;
    _spring.forward();
  }

  void _cancel(PointerEvent event) {
    if (event.pointer != _down?.pointer) return;
    _down = null;
    _spring.value = 1;
  }

  @override
  void dispose() {
    _spring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = MediaQuery.disableAnimationsOf(context);
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (event) {
        if (reduced || !widget.enabled || _down != null) return;
        _down = event;
        _spring.value = 0;
        _spring.animateTo(.24);
      },
      onPointerMove: (event) {
        final start = _down;
        if (start != null &&
            (start.position - event.position).distanceSquared > 100) {
          _cancel(event);
        }
      },
      onPointerUp: _release,
      onPointerCancel: _cancel,
      child: AnimatedBuilder(
        animation: _spring,
        child: widget.child,
        builder: (_, child) {
          final t = reduced ? 1.0 : _spring.value;
          final press = t < .24
              ? Curves.easeOut.transform(t / .24)
              : 1 - Curves.easeOutBack.transform((t - .24) / .76);
          return Transform.scale(
            scale: 1 - press * widget.depth,
            transformHitTests: false,
            child: child,
          );
        },
      ),
    );
  }
}

/// Share the enclosing route's clock. Scrolling or filtering a long list
/// after opening the sheet never starts new entrance animations.
class MotionRow extends StatelessWidget {
  const MotionRow(this.index, this.child, {super.key, this.fromSide = false});
  final int index;
  final bool fromSide;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    final delay = .12 + index.clamp(0, 6) * .055;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, child) {
        final time = Navigator.of(context).userGestureInProgress
            ? 1.0
            : ((animation.value - delay) / (1 - delay)).clamp(0.0, 1.0);
        final rest = 1 - Curves.easeOutCubic.transform(time);
        return Opacity(
          opacity: 1 - rest,
          child: Transform.translate(
            offset: fromSide ? Offset(-36 * rest, 0) : Offset(0, 32 * rest),
            child: child,
          ),
        );
      },
    );
  }
}

// A zero-duration AnimatedSize can request layout from inside performLayout.
class MotionSize extends StatelessWidget {
  const MotionSize({
    super.key,
    required this.child,
    required this.duration,
    required this.curve,
    this.alignment = Alignment.center,
  });
  final Widget child;
  final Duration duration;
  final Curve curve;
  final Alignment alignment;
  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: duration,
          curve: curve,
          alignment: alignment,
          child: child,
        );
}

/// Only the new label determines the target width. Old labels cannot steal
/// space from the adjacent controls during quick successive taps.
class MotionLabel extends StatelessWidget {
  const MotionLabel(
    this.value,
    this.child, {
    super.key,
    this.align = Alignment.centerLeft,
  });
  final Object? value;
  final Widget child;
  final Alignment align;

  static Widget _roll(Widget child, Animation<double> animation) =>
      AnimatedBuilder(
        animation: animation,
        child: child,
        builder: (_, child) {
          final exiting = animation.status == AnimationStatus.reverse;
          final t = animation.value;
          return Opacity(
            opacity: t,
            child: FractionalTranslation(
              translation: Offset(0, (exiting ? -.72 : .72) * (1 - t)),
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.identity()
                  ..setEntry(3, 2, .002)
                  ..rotateX((exiting ? -1 : 1) * (1 - t) * 1.06),
                child: child,
              ),
            ),
          );
        },
      );

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return ClipRect(
      child: AnimatedSize(
        duration: motionTime(context),
        curve: ocEase,
        alignment: align,
        child: AnimatedSwitcher(
          duration: motionTime(context, 310),
          reverseDuration: motionTime(context, 180),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: _roll,
          layoutBuilder: (current, old) => Stack(
            alignment: align,
            children: [
              for (final item in old)
                Positioned.fill(
                  key: item.key,
                  child: ExcludeSemantics(
                    child: Align(alignment: align, child: item),
                  ),
                ),
              ?current,
            ],
          ),
          child: KeyedSubtree(key: ValueKey(value), child: child),
        ),
      ),
    );
  }
}

/// Retain the body through the closing frame, then release it completely.
class MotionFold extends StatelessWidget {
  const MotionFold(this.open, this.child, {super.key, this.horizontal = false});
  final bool open, horizontal;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return open ? child : const SizedBox.shrink();
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(end: open ? 1 : 0),
      duration: motionTime(context, open ? 310 : 240),
      curve: Curves.easeOutCubic,
      child: child,
      builder: (_, t, body) => t == 0
          ? const SizedBox.shrink()
          : ClipRect(
              child: Align(
                alignment: horizontal
                    ? Alignment.centerLeft
                    : Alignment.topCenter,
                heightFactor: horizontal ? 1 : t,
                widthFactor: horizontal ? t : 1,
                child: IgnorePointer(
                  ignoring: !open,
                  child: Opacity(
                    opacity: t,
                    child: Transform.translate(
                      offset: horizontal
                          ? Offset(-10 * (1 - t), 0)
                          : Offset(0, -12 * (1 - t)),
                      child: body,
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Animate the existing subtree in place so text fields and scroll positions
/// survive, and avoid painting the previous session over the next one.
class MotionEnter extends StatefulWidget {
  const MotionEnter(this.value, this.child, {super.key});
  final Object? value;
  final Widget child;
  @override
  State<MotionEnter> createState() => _MotionEnterState();
}

class _MotionEnterState extends State<MotionEnter>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      value: 1,
      duration: const Duration(milliseconds: 335),
    );
  }

  late final _progress = _controller.drive(CurveTween(curve: ocEase));
  @override
  void didUpdateWidget(MotionEnter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value != oldWidget.value &&
        !MediaQuery.disableAnimationsOf(context)) {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? widget.child
      : FadeTransition(
          opacity: _progress,
          child: SlideTransition(
            position: _progress.drive(
              Tween(begin: const Offset(0, .042), end: Offset.zero),
            ),
            child: ScaleTransition(
              scale: _controller
                  .drive(CurveTween(curve: Curves.easeOutBack))
                  .drive(Tween(begin: .965, end: 1.0)),
              alignment: Alignment.bottomCenter,
              child: widget.child,
            ),
          ),
        );
}
