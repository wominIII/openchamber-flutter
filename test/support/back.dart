import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Feed the platform channel used by Android's OnBackAnimationCallback.
Future<void> backEvent(
  WidgetTester tester,
  String method, {
  double progress = 0,
  bool right = false,
  bool zeroStart = false,
}) async {
  final width = tester.view.physicalSize.width / tester.view.devicePixelRatio;
  final x = 5 + 125 * progress;
  final message = const StandardMethodCodec().encodeMethodCall(
    MethodCall(method, <String, dynamic>{
      'touchOffset': zeroStart
          ? <double>[0, 0]
          : <double>[right ? width - x : x, 300.0],
      'progress': progress,
      'swipeEdge': right ? 1 : 0,
    }),
  );
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/backgesture',
    message,
    (_) {},
  );
  await tester.pump();
}

Future<void> backDrag(WidgetTester tester, {bool right = false}) async {
  await backEvent(tester, 'startBackGesture', right: right);
  await backEvent(
    tester,
    'updateBackGestureProgress',
    progress: .57,
    right: right,
  );
  await tester.pump(const Duration(milliseconds: 40));
}

Future<void> backFinish(WidgetTester tester, {required bool commit}) async {
  await backEvent(tester, commit ? 'commitBackGesture' : 'cancelBackGesture');
  await tester.pumpAndSettle();
}
