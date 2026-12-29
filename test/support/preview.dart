import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/design.dart';

const phone = Size(390, 844);
const _screen = ValueKey('test-screen');
const _output = String.fromEnvironment('PREVIEW_DIR');
const _font = String.fromEnvironment('PREVIEW_FONT');
const hasFont = _font != '';
const recordFrames = bool.fromEnvironment('RECORD_STARTUP') && _output != '';

Future<void> loadPreviewAssets() async {
  await OcIcon.load();
  if (hasFont) {
    final bytes = ByteData.sublistView(await File(_font).readAsBytes());
    await (FontLoader('Preview')..addFont(Future.value(bytes))).load();
  }
}

void sizeScreen(WidgetTester tester, [Size size = phone]) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

ThemeData _theme(Brightness brightness) {
  final theme = ocTheme(brightness);
  if (!hasFont) return theme;
  final text = theme.textTheme.apply(fontFamily: 'Preview');
  ButtonStyle? font(ButtonStyle? style) =>
      style?.copyWith(textStyle: WidgetStatePropertyAll(text.labelLarge));
  return theme.copyWith(
    textTheme: text,
    primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: 'Preview'),
    filledButtonTheme: FilledButtonThemeData(
      style: font(theme.filledButtonTheme.style),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: font(theme.outlinedButtonTheme.style),
    ),
    textButtonTheme: TextButtonThemeData(
      style: font(theme.textButtonTheme.style),
    ),
  );
}

Widget previewApp(
  Widget child, {
  bool reduced = false,
  Brightness brightness = Brightness.dark,
}) => RepaintBoundary(
  key: _screen,
  child: MaterialApp(
    theme: _theme(brightness),
    debugShowCheckedModeBanner: false,
    locale: const Locale('zh'),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: child!,
    ),
    home: child,
  ),
);

Future<void> capture(
  WidgetTester tester,
  String name, {
  double scale = 1,
}) async {
  if (_output.isEmpty) return;
  final layer = tester.renderObject<RenderRepaintBoundary>(find.byKey(_screen));
  await tester.runAsync(() async {
    final image = await layer.toImage(pixelRatio: scale);
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_output/$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(png!.buffer.asUint8List());
  });
}
