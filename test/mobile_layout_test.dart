import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/connect_view.dart';
import 'package:openchamber_flutter/connection.dart';
import 'package:openchamber_flutter/design.dart';

import 'support/back.dart';
import 'support/preview.dart';

ConnectView _connect({
  List<Machine> machines = const [],
  Machine? pending,
  ValueChanged<Machine>? onConnect,
  ValueChanged<String>? unlock,
}) => ConnectView(
  machines: machines,
  pending: pending,
  onPassword: unlock,
  onCancelPassword: () {},
  onConnect: (machine, _) => onConnect?.call(machine),
  onRemove: (_) {},
  onScan: (_) {},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPreviewAssets);
  testWidgets(
    'welcome and manual entry are reachable on compact and tall phones',
    (tester) async {
      sizeScreen(tester);
      Machine? chosen;
      await tester.pumpWidget(
        previewApp(_connect(onConnect: (m) => chosen = m)),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'welcome');
      expect(tester.getTopLeft(find.byType(OcLogo)).dx, 24);
      expect(tester.getTopLeft(find.byType(OcLogo)).dy, closeTo(100.4, .01));
      if (hasFont) {
        expect(
          tester.getTopLeft(find.text('你的智能体，随时随地。')).dy,
          closeTo(156.4, 1),
        );
        expect(
          tester
              .getTopLeft(
                find.byWidgetPredicate(
                  (w) => w is OcIcon && w.name == 'scan-2',
                ),
              )
              .dy,
          closeTo(712, 1),
        );
      }
      await tester.tap(find.text('通过地址连接'));
      await tester.pumpAndSettle();
      await capture(tester, 'manual');
      if (hasFont) {
        expect(tester.getTopLeft(find.byType(SheetFrame)).dy, closeTo(321, 1));
      }
      expect(find.byType(TextField), findsNWidgets(3));
      await tester.enterText(
        find.byType(TextField).first,
        '192.168.1.74:2606/',
      );
      await tester.pumpAndSettle();
      final form = find.byType(SheetFrame);
      final initial = tester.getTopLeft(form);
      await backDrag(tester, right: true);
      expect(tester.getTopLeft(form).dy, greaterThan(initial.dy));
      await backFinish(tester, commit: false);
      expect(tester.getTopLeft(form), initial);
      expect(find.text('192.168.1.74:2606/'), findsOneWidget);
      expect(chosen, isNull);
      await tester.tap(find.text('连接'));
      await tester.pumpAndSettle();
      expect(chosen?.url, 'http://192.168.1.74:2606');
      for (final size in [
        const Size(320, 568),
        const Size(412, 915),
        const Size(780, 360),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('扫描二维码'));
        expect(tester.takeException(), isNull);
      }
    },
  );
  testWidgets('saved machine, inline password and keyboard insets', (
    tester,
  ) async {
    sizeScreen(tester);
    final machine = Machine('http://192.168.1.74:2606', label: 'Studio');
    await tester.pumpWidget(previewApp(_connect(machines: [machine])));
    await tester.pumpAndSettle();
    await capture(tester, 'saved');
    expect(tester.getSize(find.byType(OcLogo)), const Size.square(24));
    String? value;
    await tester.pumpWidget(
      previewApp(
        _connect(pending: machine, unlock: (s) => value = s),
        brightness: Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    await capture(tester, 'unlock');
    tester.view.viewInsets = const FakeViewPadding(bottom: 380);
    addTearDown(tester.view.resetViewInsets);
    await tester.enterText(find.byType(TextField), 'test pass');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('解锁并连接'));
    await tester.tap(find.text('解锁并连接'));
    expect(value, 'test pass');
  });
}
