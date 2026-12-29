import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/startup.dart';

import 'support/preview.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final calls = <Map<Object?, Object?>>[];

  setUp(() {
    calls.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(StartupOverlay.channel, (call) async {
      expect(call.method, 'stage');
      calls.add(call.arguments as Map<Object?, Object?>);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(StartupOverlay.channel, null),
    );
  });

  Widget show(
    LaunchStep step, {
    bool reduced = false,
    bool light = false,
    VoidCallback? onTap,
  }) => previewApp(
    StartupOverlay(
      step: step,
      device: 'Studio',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: const SizedBox.expand(),
      ),
    ),
    reduced: reduced,
    brightness: light ? Brightness.light : Brightness.dark,
  );

  testWidgets(
    'one native stage call per transition, no Flutter animation loop',
    (tester) async {
      sizeScreen(tester);
      for (final step in [
        LaunchStep.boot,
        LaunchStep.connecting,
        LaunchStep.restoring,
        LaunchStep.ready,
      ]) {
        await tester.pumpWidget(show(step));
        await tester.pumpWidget(show(step));
        await tester.pumpAndSettle();
      }
      expect(calls.map((e) => e['stage']), [
        'boot',
        'connecting',
        'restoring',
        'ready',
      ]);
      expect(calls[1]['title'], '连接中');
      expect(calls[1]['device'], 'Studio');
      expect(calls[2]['device'], 'Studio');
      expect(calls[2]['title'], calls[1]['title']);
      expect(calls[2]['linked'], '已连接');
      expect(calls[2]['delayed'], contains('恢复会话'));
      expect(find.byType(LinearProgressIndicator), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.binding.transientCallbackCount, 0);
    },
  );

  testWidgets(
    'retry forwards scan label, reduced motion, theme and safe area',
    (tester) async {
      sizeScreen(tester, const Size(1080, 2354));
      tester.view.devicePixelRatio = 3;
      tester.view.viewPadding = const FakeViewPadding(bottom: 63);
      addTearDown(tester.view.resetViewPadding);
      for (final step in [
        LaunchStep.scanning,
        LaunchStep.ready,
        LaunchStep.connecting,
      ]) {
        await tester.pumpWidget(show(step, reduced: true, light: true));
        await tester.pumpAndSettle();
      }
      expect(calls.first['title'], '连接中');
      expect(calls.first['device'], isEmpty);
      expect(calls.last['dark'], isFalse);
      expect(calls.last['reduced'], isTrue);
      expect(calls.last['bottom'], 21.0);
      expect(calls.last['stage'], 'connecting');
    },
  );

  testWidgets('hidden page cannot receive taps while connecting', (
    tester,
  ) async {
    var taps = 0;
    void hit() => taps++;
    await tester.pumpWidget(show(LaunchStep.connecting, onTap: hit));
    await tester.tapAt(const Offset(150, 200));
    expect(taps, 0);
    await tester.pumpWidget(show(LaunchStep.ready, onTap: hit));
    await tester.tapAt(const Offset(150, 200));
    expect(taps, 1);
  });
}
