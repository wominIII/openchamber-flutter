import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/code_view.dart';
import 'package:openchamber_flutter/code_syntax.dart';
import 'support/preview.dart';

const sample = '''// Select the reasoning level
Future<void> _variant(BuildContext context) async {
  final value = await _pick<String>(
    context,
    'Thinking',
    [
      for (final level in levels)
        Choice(
          value: level,
          selected: level == current,
          icon: 'brain',
        ),
    ],
  );
  if (value == null) return;
  chat.setVariant(value);
}''';

void main() {
  setUpAll(() async {
    await loadPreviewAssets();
    if (hasFont && Platform.isWindows) {
      final data = await File('C:/Windows/Fonts/consola.ttf').readAsBytes();
      await (FontLoader(
        'monospace',
      )..addFont(Future.value(ByteData.sublistView(data)))).load();
    }
  });
  test('Dart tokens retain indentation and newlines with both themes', () {
    expect(codeLanguage('', sample), 'dart');
    expect(codeLanguage('src/view.tsx', ''), 'typescript');
    for (final dark in [true, false]) {
      final rows = highlightLines(sample.split('\n'), 'dart', dark);
      expect(
        rows.map((row) => row.map((span) => span.text).join()).join('\n'),
        sample,
      );
      expect(
        rows
            .expand((e) => e)
            .map((e) => e.style?.color)
            .whereType<Color>()
            .toSet()
            .length,
        greaterThanOrEqualTo(3),
      );
    }
  });
  testWidgets(
    'large snippets copy the original and keep the inline view bounded',
    (tester) async {
      sizeScreen(tester, const Size(320, 640));
      final original = List.generate(
        400,
        (i) => "  final label$i = '示例';",
      ).join('\r\n');
      String? copied;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await tester.pumpWidget(
        previewApp(
          Scaffold(
            body: SingleChildScrollView(
              child: CodeCard(original, hint: 'lib/main.dart'),
            ),
          ),
          brightness: Brightness.light,
          reduced: true,
        ),
      );
      await tester.pumpAndSettle();
      await capture(tester, 'code-light', scale: 2);
      await tester.tap(find.bySemanticsLabel('复制完整内容'));
      await tester.pump();
      expect(copied, original);
      await tester.tap(find.text('展开前 80 行'));
      await tester.pumpAndSettle();
      expect(tester.widget<CodeView>(find.byType(CodeView)).limit, 80);
      expect(find.text('81'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'expand preserves code, supports horizontal pan, wrap and fullscreen',
    (tester) async {
      sizeScreen(tester);
      await tester.pumpWidget(
        previewApp(
          const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(12),
              child: Column(
                children: [
                  CodeCard(sample, hint: 'dart'),
                  SizedBox(height: 14),
                  CodeCard(
                    '@@ -8,1 +8,2 @@\n-  chat.setVariant(value);\n+  if (value == null) return;\n+  chat.setVariant(value);',
                    hint: 'diff',
                    label: '变更',
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('17'), findsNothing);
      await tester.tap(find.text('展开全部 17 行'));
      await tester.pump();
      final start = tester.getSize(find.byType(CodeCard).first).height;
      await tester.pump(const Duration(milliseconds: 90));
      final mid = tester.getSize(find.byType(CodeCard).first).height;
      await tester.pumpAndSettle();
      expect(mid, greaterThan(start));
      expect(mid, lessThan(tester.getSize(find.byType(CodeCard).first).height));
      expect(find.text('17'), findsOneWidget);
      await capture(tester, 'code', scale: 2);
      final pan = find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.right,
          )
          .first;
      await tester.drag(pan, const Offset(-80, 0));
      await tester.pumpAndSettle();
      expect(
        tester.state<ScrollableState>(pan).position.pixels,
        greaterThan(0),
      );
      await tester.tap(find.bySemanticsLabel('自动换行').first);
      await tester.pumpAndSettle();
      expect(tester.widget<CodeView>(find.byType(CodeView).first).wrap, isTrue);
      await tester.tap(find.bySemanticsLabel('全屏查看').first);
      await tester.pumpAndSettle();
      expect(tester.widget<CodeView>(find.byType(CodeView)).limit, isNull);
      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(find.text('收起'), findsOneWidget);
    },
  );
}
