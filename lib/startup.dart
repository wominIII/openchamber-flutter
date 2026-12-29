import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'design.dart';

enum LaunchStep { boot, connecting, scanning, restoring, ready }

/// The Android window owns the splash from process launch through the reveal.
/// Only send state changes, after the UI behind the native view has been built.
class StartupOverlay extends StatefulWidget {
  const StartupOverlay({
    super.key,
    required this.step,
    required this.child,
    this.device,
  });

  static const channel = OptionalMethodChannel('dev.openchamber/launch');
  final LaunchStep step;
  final String? device;
  final Widget child;

  @override
  State<StartupOverlay> createState() => _StartupOverlayState();
}

class _StartupOverlayState extends State<StartupOverlay> {
  Map<String, Object>? _last;

  @override
  Widget build(BuildContext context) {
    final step = widget.step;
    final name = switch (step) {
      LaunchStep.connecting || LaunchStep.restoring => widget.device ?? '',
      _ => '',
    };
    final showsStatus = step != LaunchStep.boot && step != LaunchStep.ready;
    final data = <String, Object>{
      'stage': step.name,
      'title': showsStatus ? tr(context, '连接中', 'Connecting') : '',
      'linked': tr(context, '已连接', 'Connected'),
      'delayed': tr(context, '仍在恢复会话…', 'Still restoring the session…'),
      'device': name,
      'dark': Theme.of(context).brightness == Brightness.dark,
      'reduced': MediaQuery.disableAnimationsOf(context),
      'bottom': MediaQuery.viewPaddingOf(context).bottom,
    };
    if (_last == null || data.entries.any((e) => _last![e.key] != e.value)) {
      _last = data;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_last, data)) {
          unawaited(StartupOverlay.channel.invokeMethod<void>('stage', data));
        }
      });
    }
    final busy = step != LaunchStep.ready;
    return ExcludeSemantics(
      excluding: busy,
      child: IgnorePointer(ignoring: busy, child: widget.child),
    );
  }
}
