import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/api.dart';
import 'package:openchamber_flutter/chat_state.dart';
import 'package:openchamber_flutter/connect_view.dart';
import 'package:openchamber_flutter/connection.dart';
import 'package:openchamber_flutter/design.dart';
import 'package:openchamber_flutter/home.dart';
import 'package:openchamber_flutter/main.dart';
import 'package:openchamber_flutter/sessions.dart';
import 'package:openchamber_flutter/settings.dart';
import 'package:openchamber_flutter/startup.dart';
import 'package:openchamber_flutter/task_capsule.dart';
import 'package:openchamber_flutter/workspace.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import 'support/back.dart';
import 'support/preview.dart';

class _Store extends MachineStore {
  @override
  Future<List<Machine>> read() async => [];
}

class _LocalApi extends OcApi {
  _LocalApi() : super('http://localhost:2606');
  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async =>
      switch (path) {
        '/api/git/status' => {'files': [], 'current': 'main'},
        '/api/config/settings' => {
          'workStatusPanelEnabled': true,
          'nativeNotificationsEnabled': false,
          'notifyOnCompletion': true,
          'notifyOnQuestion': true,
          'notifyOnError': true,
        },
        _ => [],
      };
}

Finder _button(String name) =>
    find.byWidgetPredicate((w) => w is OcButton && w.icon == name);

Color _folderInk(WidgetTester tester, String path) {
  final paint = tester.widget<CustomPaint>(
    find.descendant(
      of: find.byKey(ValueKey('folder:$path')),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.size == const Size.square(18),
      ),
    ),
  );
  final canvas = TestRecordingCanvas();
  paint.painter!.paint(canvas, paint.size);
  final strokes = canvas.invocations
      .map((call) => call.invocation.positionalArguments.lastOrNull)
      .whereType<Paint>()
      .where((paint) => paint.style == PaintingStyle.stroke);
  // Paint stores the channels as floats. Compare the rendered 8-bit colors.
  return Color(strokes.map((stroke) => stroke.color.toARGB32()).toSet().single);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadPreviewAssets);
  late ChatState chat;
  late Widget home;
  setUp(() {
    SharedPreferencesAsyncPlatform.instance =
        InMemorySharedPreferencesAsync.empty();
    chat = ChatState(_LocalApi())
      ..directory = '/home/demo/Studio'
      ..providerId = 'openai'
      ..modelId = 'gpt-5'
      ..agent = 'build'
      ..agents = [
        {'name': 'build'},
        {'name': 'plan'},
      ]
      ..models = [
        {
          'id': 'gpt-5',
          'name': 'GPT-5',
          'providerId': 'openai',
          'providerName': 'OpenAI',
        },
      ]
      ..projects = [
        {'id': 'studio', 'path': '/home/demo/Studio', 'label': 'Studio'},
      ]
      ..sessions = [
        for (final (i, title) in ['组件布局', '启动动画', '界面配色'].indexed)
          {
            'id': 'ses_$i',
            'directory': '/home/demo/Studio',
            'title': title,
            'time': {
              'updated':
                  DateTime.now().millisecondsSinceEpoch - (i + 1) * 120000,
            },
          },
      ];
    home = MobileHome(
      chat: chat,
      machine: Machine('http://localhost:2606', label: 'Studio'),
      onMachines: () {},
      themeMode: ThemeMode.dark,
      locale: 'zh',
      onPreferences: (_, _) {},
    );
  });
  tearDown(() {
    chat.dispose();
    chat.api.close();
  });

  testWidgets('first boot without saved machines opens the connection view', (
    tester,
  ) async {
    sizeScreen(tester);
    await tester.pumpWidget(OpenChamberApp(store: _Store()));
    await tester.pumpAndSettle();
    expect(find.byType(ConnectView), findsOneWidget);
    expect(
      tester.widget<StartupOverlay>(find.byType(StartupOverlay)).step,
      LaunchStep.ready,
    );
  });

  testWidgets('phone composer matches the original safe-area geometry', (
    tester,
  ) async {
    sizeScreen(tester);
    chat
      ..directory = ''
      ..projects = []
      ..modelId = ''
      ..providerId = ''
      ..agent = '';
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    final composer = find.byKey(const ValueKey('mobile-composer'));
    expect(tester.getRect(composer), const Rect.fromLTWH(12, 728, 366, 84));
    await capture(tester, 'no-project');
    addTearDown(tester.view.resetPadding);
    for (final inset in [10.0, 24.0]) {
      tester.view.padding = FakeViewPadding(bottom: inset);
      await tester.pumpAndSettle();
      expect(tester.getRect(composer).bottom, inset < 16 ? 812 : 804);
    }
  });

  testWidgets(
    'session group reverses mid-fold and selection starts immediately',
    (tester) async {
      sizeScreen(tester);
      await tester.pumpWidget(previewApp(home));
      await tester.pumpAndSettle();
      await tester.tap(_button('list-unordered'));
      await tester.pumpAndSettle();
      final group = find.byKey(ValueKey('group:${chat.directory}'));
      final height = tester.getSize(group).height;
      final header = find.text('Studio').first;
      await tester.tap(header);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(tester.getSize(group).height, inExclusiveRange(0, height));
      await tester.tap(header);
      await tester.pumpAndSettle();
      expect(tester.getSize(group).height, height);
      await tester.tap(find.text('启动动画'));
      expect(chat.sessionId, 'ses_1');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(
        tester.getTopLeft(find.byType(SessionsPage)).dx,
        inExclusiveRange(-390, 0),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SessionsPage), findsNothing);
    },
  );

  testWidgets('reduced motion skips roll, fold and drawer transitions', (
    tester,
  ) async {
    sizeScreen(tester);
    await tester.pumpWidget(previewApp(home, reduced: true));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-agent')));
    await tester.pump();
    expect(chat.agent, 'plan');
    expect(find.text('开发'), findsNothing);
    await tester.tap(_button('list-unordered'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Studio').first);
    await tester.pump();
    expect(find.text('启动动画'), findsNothing);
  });

  testWidgets(
    'folder state survives search and both edges of predictive back',
    (tester) async {
      sizeScreen(tester);
      await tester.pumpWidget(previewApp(home));
      await tester.pumpAndSettle();
      final folder = find.byKey(ValueKey('folder:${chat.directory}'));
      final panel = find.byType(SessionsPage);
      final session = find.text('启动动画');
      await tester.tap(_button('list-unordered'));
      await tester.pumpAndSettle();
      await tester.tap(folder);
      await tester.pumpAndSettle();
      expect(session, findsNothing);
      final search = find.descendant(
        of: panel,
        matching: find.byType(TextField),
      );
      await tester.enterText(search, '启动');
      await tester.pumpAndSettle();
      expect(session, findsOneWidget);
      await tester.tap(folder);
      await tester.pumpAndSettle();
      expect(session, findsNothing);
      await tester.enterText(search, '');
      await tester.pumpAndSettle();
      expect(session, findsNothing);
      final before = tester.getRect(panel);
      for (final right in [false, true]) {
        await backDrag(tester, right: right);
        final preview = tester.getRect(panel);
        expect(preview.width, lessThan(before.width));
        expect(preview.right, inExclusiveRange(160, 250));
        expect(find.byKey(const ValueKey('mobile-composer')), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.getRect(panel), preview);
        expect(session, findsNothing);
        await backFinish(tester, commit: false);
        expect(tester.getRect(panel), before);
        expect(session, findsNothing);
      }
      await backDrag(tester);
      final edge = tester.getRect(panel).right;
      await backEvent(tester, 'commitBackGesture');
      expect(tester.getRect(panel).right, closeTo(edge, .1));
      await tester.pump(const Duration(milliseconds: 52));
      expect(tester.getRect(panel).right, lessThan(edge));
      await tester.pumpAndSettle();
      expect(panel, findsNothing);
      await tester.tap(_button('list-unordered'));
      await tester.pumpAndSettle();
      expect(folder, findsOneWidget);
      expect(session, findsNothing);
      await tester.tap(folder);
      await tester.pumpAndSettle();
      expect(session, findsOneWidget);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets(
      'project folder colors survive folding and search in $brightness',
      (tester) async {
        sizeScreen(tester, const Size(360, 784));
        final dark = brightness == Brightness.dark;
        final theme = dark ? OcColors.dark : OcColors.light;
        chat.projects.first['color'] = ' #3E63DD ';
        chat.projects.addAll([
          {'path': '/docs', 'label': '文档站', 'color': '#30a46c'},
          {'path': '/mobile', 'label': '移动客户端', 'color': '#8e4ec6'},
          {'path': '/tools', 'label': '开发工具', 'color': 'primary'},
          {
            'path': '/design',
            'label': '设计系统',
            'icon': {'color': '#d6409f'},
          },
          {'path': '/data', 'label': '数据分析', 'color': '#d6a312'},
        ]);
        chat.sessions.addAll([
          {'id': 'doc', 'directory': '/docs', 'title': '整理接入指南'},
          {'id': 'app', 'directory': '/mobile', 'title': '优化返回手势'},
          {'id': 'cli', 'directory': '/tools', 'title': '离线构建'},
          {'id': 'design', 'directory': '/design', 'title': '调整字号'},
          {'id': 'data', 'directory': '/data', 'title': '周报图表'},
          {'id': 'tmp', 'directory': '/scratch', 'title': '临时会话'},
        ]);
        await tester.pumpWidget(previewApp(home, brightness: brightness));
        await tester.pumpAndSettle();
        await tester.tap(_button('list-unordered'));
        await tester.pumpAndSettle();
        const blue = Color(0xff3e63dd);
        expect(_folderInk(tester, chat.directory), blue);
        expect(_folderInk(tester, '/docs'), const Color(0xff30a46c));
        expect(_folderInk(tester, '/tools'), theme.primary);
        expect(_folderInk(tester, '/design'), const Color(0xffd6409f));
        final fallback = _folderInk(tester, '/scratch');
        for (final path in chat.projects.map((p) => p['path'] as String)) {
          final ink = _folderInk(tester, path).computeLuminance() + .05;
          final bg = theme.bg.computeLuminance() + .05;
          expect(dark ? ink / bg : bg / ink, greaterThanOrEqualTo(3));
        }
        await tester.tap(find.byKey(const ValueKey('folder:/docs')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 125));
        expect(_folderInk(tester, '/docs'), const Color(0xff30a46c));
        await tester.pumpAndSettle();
        expect(_folderInk(tester, '/docs'), const Color(0xff30a46c));
        await capture(tester, 'folders-${brightness.name}', scale: 2);
        final search = find.descendant(
          of: find.byType(SessionsPage),
          matching: find.byType(TextField),
        );
        await tester.enterText(search, '临时会话');
        await tester.pumpAndSettle();
        expect(_folderInk(tester, '/scratch'), fallback);
        await tester.enterText(search, '启动动画');
        await tester.pumpAndSettle();
        expect(_folderInk(tester, chat.directory), blue);
      },
    );
  }

  testWidgets('unconfigured folders keep their own color after reordering', (
    tester,
  ) async {
    sizeScreen(tester);
    chat.projects = [
      {'path': '/demo/1', 'label': 'App 1'},
      {'path': '/demo/2', 'label': 'App 2', 'color': '#broken'},
      {'path': '/demo/3', 'label': 'App 3', 'color': null},
    ];
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    await tester.tap(_button('list-unordered'));
    await tester.pumpAndSettle();
    final colors = {
      for (var i = 1; i <= 3; i++) '/demo/$i': _folderInk(tester, '/demo/$i'),
    };
    expect(colors.values.toSet(), hasLength(3));
    await backDrag(tester);
    await backFinish(tester, commit: true);
    chat.projects = chat.projects.reversed.toList();
    await tester.tap(_button('list-unordered'));
    await tester.pumpAndSettle();
    for (final entry in colors.entries) {
      expect(_folderInk(tester, entry.key), entry.value);
    }
  });

  testWidgets('workspace always retreats right from either Android edge', (
    tester,
  ) async {
    sizeScreen(tester);
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    await tester.tap(_button('pencil-ruler-2'));
    await tester.pumpAndSettle();
    final panel = find.byType(WorkspacePage);
    for (final right in [false, true]) {
      await backDrag(tester, right: right);
      expect(tester.getRect(panel).left, inExclusiveRange(140, 230));
      await backFinish(tester, commit: right);
      if (!right) expect(tester.getRect(panel).left, 0);
    }
    expect(panel, findsNothing);
  });

  testWidgets('large folders mount nearby rows, vertical drags stay in list', (
    tester,
  ) async {
    sizeScreen(tester);
    chat.sessions = [
      for (var i = 0; i < 500; i++)
        {'id': 'item$i', 'title': 'Row $i', 'directory': chat.directory},
    ];
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    await tester.tap(_button('list-unordered'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('显示更多'));
    await tester.pumpAndSettle();
    final visible = find.textContaining(RegExp(r'^Row \d+$'));
    expect(visible.evaluate().length, inInclusiveRange(9, 40));
    expect(find.text('Row 499'), findsNothing);
    final startY = tester.getTopLeft(find.text('Row 4')).dy;
    final drag = await tester.startGesture(const Offset(18, 450));
    await drag.moveBy(const Offset(3, -70));
    await drag.moveBy(const Offset(65, -65));
    await tester.pump();
    expect(tester.getTopLeft(find.text('Row 4')).dy, lessThan(startY));
    expect(tester.getRect(find.byType(SessionsPage)).left, 0);
    await drag.up();
    await tester.pumpAndSettle();
    expect(find.byType(SessionsPage), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -680));
    await tester.pumpAndSettle();
    expect(find.text('Row 0'), findsNothing);
    expect(visible.evaluate().length, inInclusiveRange(9, 48));
    await tester.drag(find.byType(ListView), const Offset(0, 900));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('folder:${chat.directory}')));
    await tester.pumpAndSettle();
    expect(visible, findsNothing);
  });

  testWidgets(
    'ordinary edge drag previews before release, cancels or commits',
    (tester) async {
      sizeScreen(tester);
      await tester.pumpWidget(previewApp(home));
      await tester.pumpAndSettle();
      await tester.tap(_button('list-unordered'));
      await tester.pumpAndSettle();
      final panel = find.byType(SessionsPage);
      for (final right in [false, true]) {
        final start = Offset(right ? 369 : 21, 423);
        final drag = await tester.startGesture(start);
        await drag.moveTo(const Offset(195, 423));
        await tester.pump();
        expect(tester.getRect(panel).right, closeTo(228, .1));
        if (!right) {
          await drag.moveTo(start);
          await tester.pump();
        }
        await drag.up();
        await tester.pumpAndSettle();
        if (!right) expect(tester.getRect(panel).right, 390);
      }
      expect(panel, findsNothing);
    },
  );

  testWidgets('Android can take over a cancelled touch or start at zero', (
    tester,
  ) async {
    sizeScreen(tester);
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    await tester.tap(_button('list-unordered'));
    await tester.pumpAndSettle();
    final panel = find.byType(SessionsPage);
    for (final systemFirst in [false, true]) {
      final drag = await tester.startGesture(const Offset(9, 622));
      await drag.moveBy(const Offset(25, 0));
      await tester.pump();
      if (!systemFirst) await drag.cancel();
      await backEvent(tester, 'startBackGesture', zeroStart: true);
      if (systemFirst) await drag.cancel();
      await backEvent(tester, 'updateBackGestureProgress', progress: .5);
      final edge = tester.getRect(panel).right;
      expect(edge, inExclusiveRange(180, 260));
      await backEvent(tester, 'updateBackGestureProgress', progress: .25);
      expect(tester.getRect(panel).right, greaterThan(edge));
      await backFinish(tester, commit: false);
      expect(tester.getRect(panel).right, 390);
    }
    await backEvent(tester, 'startBackGesture', zeroStart: true);
    await backEvent(tester, 'updateBackGestureProgress', progress: .6);
    expect(tester.getRect(panel).right, lessThan(210));
    await backFinish(tester, commit: true);
    expect(panel, findsNothing);
    expect(find.byType(MobileHome), findsOneWidget);
  });

  testWidgets('task capsule is opt-in and tests only the local phone', (
    tester,
  ) async {
    sizeScreen(tester, const Size(360, 784));
    final messenger = tester.binding.defaultBinaryMessenger;
    const channel = TaskCapsule.channel;
    final calls = <String>[];
    var granted = false;
    var enabled = false;
    var promoted = false;
    var preview = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      expect(call.arguments, {'zh': true});
      switch (call.method) {
        case 'enable':
          enabled = granted;
        case 'disable':
          enabled = false;
          preview = false;
        case 'settings':
          return true;
        case 'preview':
          return preview = true;
      }
      return {
        'allowed': granted,
        'enabled': enabled,
        'testing': preview,
        'promotion': promoted,
        'promoted': preview && promoted,
      };
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    await tester.tap(_button('list-unordered'));
    await tester.pumpAndSettle();
    await tester.tap(_button('settings-3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('通知'));
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('task-capsule'));
    expect(calls, ['status']);
    expect(find.text('测试 8 秒'), findsNothing);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('请先允许'), findsOneWidget);
    expect(find.text('测试 8 秒'), findsNothing);
    await tester.tap(find.text('系统设置'));
    await tester.pumpAndSettle();
    expect(calls.last, 'settings');
    granted = true;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('普通通知'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    for (final supported in [false, true]) {
      promoted = supported;
      await tester.tap(find.text('测试 8 秒'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 900));
      await tester.pumpAndSettle();
      expect(find.textContaining(supported ? '已将测试通知' : '暂未'), findsOneWidget);
    }
    expect(
      tester
          .widget<SwitchListTile>(find.widgetWithText(SwitchListTile, '原生通知'))
          .value,
      isFalse,
    );
    // Capture the enabled controls without the simulated system test result.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.textContaining('已将测试通知'), findsNothing);
    await capture(tester, 'capsule', scale: 2);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(calls.last, 'disable');
    expect(find.text('测试 8 秒'), findsNothing);
    expect(find.textContaining('已将测试通知'), findsNothing);
  });

  testWidgets(
    'predictive back previews settings details and pops one level at a time',
    (tester) async {
      sizeScreen(tester);
      await tester.pumpWidget(previewApp(home));
      await tester.pumpAndSettle();
      await tester.tap(_button('list-unordered'));
      await tester.pumpAndSettle();
      await tester.tap(_button('settings-3'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('外观'));
      await tester.pumpAndSettle();
      final detail = find.text('语言');
      final origin = tester.getTopLeft(detail);
      await backDrag(tester);
      expect(tester.getTopLeft(detail).dx, greaterThan(origin.dx));
      await backFinish(tester, commit: false);
      expect(tester.getTopLeft(detail), origin);
      await backDrag(tester, right: true);
      await backFinish(tester, commit: true);
      expect(detail, findsNothing);
      expect(find.byType(SettingsPage), findsOneWidget);
      await backDrag(tester);
      await backFinish(tester, commit: true);
      expect(find.byType(SettingsPage), findsNothing);
      expect(find.byType(SessionsPage), findsOneWidget);
    },
  );

  testWidgets(
    'a predictive model sheet dismissal can be cancelled without selecting a model',
    (tester) async {
      sizeScreen(tester);
      await tester.pumpWidget(previewApp(home));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('chat-model')));
      await tester.pumpAndSettle();
      final option = find
          .descendant(
            of: find.byType(BottomSheet),
            matching: find.text('GPT-5'),
          )
          .last;
      final origin = tester.getTopLeft(option);
      await backDrag(tester);
      expect(tester.getTopLeft(option).dy, greaterThan(origin.dy));
      await backFinish(tester, commit: false);
      expect(tester.getTopLeft(option), origin);
      await backDrag(tester, right: true);
      await backFinish(tester, commit: true);
      expect(find.byType(BottomSheet), findsNothing);
      expect(chat.modelId, 'gpt-5');
    },
  );

  if (const bool.fromEnvironment('RECORD_MOTION')) {
    testWidgets('preview model and session transitions', (tester) async {
      sizeScreen(tester);
      chat.models = [
        for (final name in [
          'GPT-6.3 Astra Fast',
          'Claude Opus',
          'Gemini Flash',
          'DeepSeek V3',
          'Qwen Coder',
          'Kimi K2',
        ])
          {
            'id': name,
            'name': name,
            'providerId': 'magpie',
            'providerName': 'Magpie',
            'variants': ['high', 'max'],
          },
      ];
      chat.setModel('magpie', chat.models.first['id']);
      await tester.pumpWidget(previewApp(home));
      await tester.pumpAndSettle();
      var frame = 0;
      Future<void> frames(int count) async {
        for (var i = 0; i < count; i++) {
          await tester.pump(const Duration(microseconds: 33333));
          await capture(tester, 'ui${(frame++).toString().padLeft(3, '0')}');
        }
      }

      Future<void> previewBack({
        required bool right,
        required bool commit,
      }) async {
        await backEvent(tester, 'startBackGesture', right: right);
        for (int i = 1; i <= 16; i++) {
          await backEvent(
            tester,
            'updateBackGestureProgress',
            right: right,
            progress: .63 * Curves.easeInOutCubic.transform(i / 16),
          );
          await frames(1);
        }
        await frames(5);
        await backEvent(
          tester,
          commit ? 'commitBackGesture' : 'cancelBackGesture',
        );
        await frames(15);
      }

      await frames(9);
      for (final name in ['agent', 'variant', 'variant', 'model']) {
        await tester.tap(find.byKey(ValueKey('chat-$name')));
        await frames(name == 'model' ? 30 : 15);
      }
      await tester.tap(find.text('Claude Opus'));
      await frames(19);
      await tester.tap(_button('list-unordered'));
      await frames(18);
      for (var i = 0; i < 2; i++) {
        await tester.tap(find.text('Studio').first);
        await frames(16);
      }
      await previewBack(right: true, commit: false);
      expect(find.text('启动动画'), findsOneWidget);
      await previewBack(right: false, commit: true);
      expect(find.byType(SessionsPage), findsNothing);
    });
  }

  testWidgets('phone header, full-width sessions, settings and workspace', (
    tester,
  ) async {
    sizeScreen(tester);
    await tester.pumpWidget(previewApp(home));
    await tester.pumpAndSettle();
    expect(tester.getCenter(_button('list-unordered')), const Offset(28, 28));
    expect(tester.getCenter(_button('pencil-ruler-2')), const Offset(362, 28));
    await capture(tester, 'chat');
    await tester.tap(_button('list-unordered'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final panel = find.byType(SessionsPage);
    expect(tester.getTopLeft(panel).dx, inExclusiveRange(-390, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(panel), phone);
    expect(find.text('启动动画'), findsOneWidget);
    await capture(tester, 'sessions');
    await tester.tap(_button('settings-3'));
    await tester.pumpAndSettle();
    expect(find.byType(SettingsPage), findsOneWidget);
    await capture(tester, 'settings');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(384, 300), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(panel, findsNothing);
    await tester.dragFrom(const Offset(385, 300), const Offset(-160, 0));
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(WorkspacePage)), phone);
    await capture(tester, 'workspace');
    await tester.dragFrom(const Offset(5, 300), const Offset(160, 0));
    await tester.pumpAndSettle();
    expect(find.byType(WorkspacePage), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact landscape and docked tablet layout', (tester) async {
    sizeScreen(tester);
    await tester.pumpWidget(previewApp(home, brightness: Brightness.light));
    for (final size in [
      const Size(320, 568),
      const Size(740, 360),
      const Size(1024, 768),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.byType(SessionsPage), findsOneWidget);
    await tester.tap(_button('pencil-ruler-2'));
    await tester.pumpAndSettle();
    expect(find.byType(WorkspacePage), findsOneWidget);
    expect(find.byType(SessionsPage), findsOneWidget);
    await capture(tester, 'tablet');
  });

  if (recordFrames) {
    testWidgets(
      'export the Flutter page behind the Android launch reveal',
      (tester) async {
        sizeScreen(tester);
        await tester.pumpWidget(previewApp(home));
        await tester.pumpAndSettle();
        await capture(tester, 'ready', scale: 2);
        await tester.pumpWidget(previewApp(home, brightness: Brightness.light));
        await tester.pumpAndSettle();
        await capture(tester, 'ready-light', scale: 2);
        expect(tester.takeException(), isNull);
      },
      timeout: const Timeout(Duration(minutes: 3)),
    );
  }
}
