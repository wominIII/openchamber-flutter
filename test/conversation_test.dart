import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/api.dart';
import 'package:openchamber_flutter/chat_state.dart';
import 'package:openchamber_flutter/code_view.dart';
import 'package:openchamber_flutter/conversation.dart';
import 'package:openchamber_flutter/design.dart';
import 'support/preview.dart';

typedef _Row = Map<String, dynamic>;

class _Offline implements OcApi {
  List<_Row> pending = [];
  final posts = <(String, Object?)>[];
  Completer<void>? holdCreate;
  Completer<_Row>? holdGoal;
  _Row metadata = {};
  bool smallModel = true;
  bool failPrompt = false;
  bool conflict = false;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async =>
      switch (path) {
        '/api/session/one/inbox' => pending,
        '/api/git/status' => {'current': 'trunk', 'isClean': true},
        '/api/config/settings' => <String, dynamic>{},
        '/api/small-model' => {'available': smallModel},
        '/api/openchamber/sessions/one/metadata' =>
          holdGoal?.future ?? {'metadata': metadata},
        '/api/openchamber/sessions/received/metadata' => {
          'metadata': {'pinned': true},
        },
        '/api/magic-prompts' => {
          'overrides': {
            'session.explore.instructions': 'Inspect the repository.',
          },
        },
        '/api/command' => {
          'data': [
            {'name': 'review', 'description': 'Review a change'},
          ],
        },
        '/api/skill' => {
          'data': [
            {'name': 'check', 'id': 'check-id'},
          ],
        },
        '/api/fs/search' => {
          'files': [
            {'path': '/work/lib/a.dart', 'relativePath': 'lib/a.dart'},
          ],
        },
        _ => throw UnsupportedError(path),
      };

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    posts.add((path, body));
    if (path.endsWith('/metadata/compare-and-set')) {
      return {
        'metadata': {'pinned': true},
        'conflict': conflict,
      };
    }
    if (path == '/api/session') await holdCreate?.future;
    if (failPrompt && path.endsWith('/prompt')) throw StateError('Unavailable');
    return {'id': 'received'};
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnsupportedError(invocation.memberName.toString());
}

class _Chat extends ChatState {
  _Chat() : super(_Offline()) {
    directory = '/work';
    projects = [
      {'path': directory, 'label': 'Workspace'},
      {'path': '/sandbox', 'label': 'Sandbox'},
    ];
    models = [
      for (final id in ['Small', 'Large'])
        {
          'id': id,
          'name': id,
          'providerId': 'local',
          'providerName': 'Local',
          'variants': ['low', 'high'],
        },
    ];
    agents = [
      {'name': 'build'},
      {'name': 'plan'},
    ];
    setModel('local', 'Small');
    setAgent('build');
  }

  final sent = <String>[];
  Completer<void>? holdSend;
  List<_Row> attachments = [];
  bool fail = false;
  String? permission;
  List<List<String>>? answers;

  void update() => notifyListeners();

  @override
  Future<void> send(String text, {List<_Row> files = const []}) async {
    attachments = files;
    if (!fail) sent.add(text);
    if (holdSend != null) await holdSend!.future;
    error = fail ? 'Unavailable' : null;
    update();
  }

  @override
  Future<void> refresh() async => update();

  @override
  Future<void> selectSession(String id, String directory) async {
    this.directory = directory;
    sessionId = id;
    error = null;
    update();
  }

  @override
  void newChat([String? directory]) {
    this.directory = directory ?? this.directory;
    sessionId = null;
    update();
  }

  @override
  Future<void> replyPermission(String id, String reply) async {
    permission = '$id/$reply';
    permissions.clear();
    update();
  }

  @override
  Future<void> replyQuestion(String id, List<List<String>> answers) async {
    this.answers = answers;
    questions.clear();
    update();
  }
}

Future<void> _mount(
  WidgetTester tester,
  _Chat chat, {
  bool chinese = false,
  Size size = const Size(390, 760),
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(chat.dispose);
  await tester.pumpWidget(
    MaterialApp(
      theme: ocTheme(Brightness.light),
      locale: Locale(chinese ? 'zh' : 'en'),
      supportedLocales: const [Locale('en'), Locale('zh')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      home: Scaffold(body: Conversation(chat: chat)),
    ),
  );
  await tester.pumpAndSettle();
}

Finder _key(String name) => find.byKey(ValueKey(name));

Future<void> _write(WidgetTester tester, String text) async {
  await tester.tap(_key('chat-pill'));
  await tester.pumpAndSettle();
  await tester.enterText(_key('chat-input'), text);
  await tester.pumpAndSettle();
}

_Row _answer(int lines, {String id = 'answer'}) => {
  'info': {'id': id, 'role': 'assistant'},
  'parts': [
    {
      'type': 'text',
      'text': List.generate(lines, (i) => '$id $i').join('\n\n'),
    },
  ],
};

Future<_Chat> _streamingChat(WidgetTester tester) async {
  final chat = _Chat()
    ..sessionId = 'one'
    ..messages = [_answer(32)];
  await _mount(tester, chat);
  chat
    ..busy = true
    ..update();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 450));
  return chat;
}

void main() {
  setUpAll(loadPreviewAssets);
  testWidgets('reading a streaming reply stays still on every painted frame', (
    tester,
  ) async {
    final chat = await _streamingChat(tester);
    final list = tester.widget<CustomScrollView>(_key('one')).controller!;
    list.jumpTo(160);
    await tester.pump();
    final paragraph = find.text('answer 20', findRichText: true).first;
    final y = tester.getTopLeft(paragraph).dy;
    expect(y, inExclusiveRange(0, 580));
    const frame = Duration(milliseconds: 16);
    for (final lines in [33, 34, 34, 37, 36, 38]) {
      chat
        ..messages = [_answer(lines)]
        ..update();
      await tester.pump(frame);
      expect(
        tester.getTopLeft(paragraph).dy,
        closeTo(y, .1),
        reason: '$lines lines',
      );
    }
    chat
      ..busy = false
      ..update();
    for (var i = 0; i < 23; i++) {
      await tester.pump(frame);
      expect(
        tester.getTopLeft(paragraph).dy,
        closeTo(y, .1),
        reason: 'end frame $i',
      );
    }
  });

  testWidgets(
    'a growing answer moves exactly with the finger, even near the bottom',
    (tester) async {
      final chat = await _streamingChat(tester);
      final paragraph = find.text('answer 23', findRichText: true).first;
      final finger = await tester.startGesture(const Offset(180, 215));
      await finger.moveBy(const Offset(0, 32));
      await tester.pump(const Duration(milliseconds: 16));
      await finger.moveBy(const Offset(0, 6));
      await tester.pump(const Duration(milliseconds: 16));
      var y = tester.getTopLeft(paragraph).dy;
      for (var i = 0; i < 12; i++) {
        final distance = i < 8 ? 11.0 : -7.0;
        await finger.moveBy(Offset(0, distance));
        chat
          ..messages = [_answer(33 + i)]
          ..update();
        await tester.pump(const Duration(milliseconds: 16));
        y += distance;
        expect(
          tester.getTopLeft(paragraph).dy,
          closeTo(y, .1),
          reason: 'drag frame $i',
        );
      }
      await finger.up();
    },
  );

  testWidgets('new paragraphs do not reverse or cancel a fling', (
    tester,
  ) async {
    final chat = await _streamingChat(tester);
    final paragraph = find.text('answer 18', findRichText: true).first;
    final list = tester.widget<CustomScrollView>(_key('one')).controller!;
    await tester.fling(_key('one'), const Offset(0, 95), 880);
    await tester.pump();
    var y = tester.getTopLeft(paragraph).dy;
    for (var i = 0; i < 9; i++) {
      chat
        ..messages = [_answer(33 + i)]
        ..update();
      await tester.pump(const Duration(milliseconds: 16));
      final next = tester.getTopLeft(paragraph).dy;
      expect(next - y, inExclusiveRange(0, 16), reason: 'fling frame $i');
      expect(list.position.isScrollingNotifier.value, isTrue);
      y = next;
    }
  });

  testWidgets(
    'a new reply below the viewport does not displace older messages',
    (tester) async {
      final chat = await _streamingChat(tester);
      final list = tester.widget<CustomScrollView>(_key('one')).controller!;
      list.jumpTo(210);
      await tester.pump();
      final paragraph = find.text('answer 20', findRichText: true).first;
      final y = tester.getTopLeft(paragraph).dy;
      final previous = chat.messages.single;
      for (final lines in [2, 3, 4, 40, 41, 42]) {
        chat
          ..messages = [previous, _answer(lines, id: 'next')]
          ..update();
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getTopLeft(paragraph).dy,
          closeTo(y, .1),
          reason: '$lines lines in next answer',
        );
      }
    },
  );

  testWidgets('return to bottom restores live following during a stream', (
    tester,
  ) async {
    final chat = await _streamingChat(tester);
    final list = tester.widget<CustomScrollView>(_key('one')).controller!;
    list.jumpTo(20);
    await tester.pump();
    chat
      ..messages = [_answer(36)]
      ..update();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(list.offset, greaterThan(56));
    final button = find
        .bySemanticsLabel(RegExp('Scroll to bottom'))
        .hitTestable();
    expect(button, findsOneWidget);
    await tester.tap(button);
    await tester.pump();
    for (var i = 0; i < 6; i++) {
      final distance = list.offset;
      chat
        ..messages = [_answer(37 + i)]
        ..update();
      await tester.pump(const Duration(milliseconds: 56));
      expect(list.offset, lessThanOrEqualTo(distance));
    }
    expect(list.offset, 0);
  });

  testWidgets(
    'a delayed send acknowledgement does not pull the reader back down',
    (tester) async {
      final chat = _Chat()
        ..sessionId = 'one'
        ..messages = [_answer(32)]
        ..holdSend = Completer<void>();
      await _mount(tester, chat);
      await _write(tester, 'Continue');
      await tester.tap(_key('chat-submit'));
      await tester.pumpAndSettle();
      expect(chat.sent, ['Continue']);
      final list = tester.widget<CustomScrollView>(_key('one')).controller!;
      list.jumpTo(170);
      await tester.pump();
      chat.holdSend!.complete();
      await tester.pumpAndSettle();
      expect(list.offset, 170);
    },
  );

  testWidgets('history stays lazy and untouched Markdown survives streaming', (
    tester,
  ) async {
    _Row entry(int id, String text) => {
      'info': {'id': 'id_$id', 'role': 'assistant'},
      'parts': [
        {'type': 'text', 'text': text},
      ],
    };
    final chat = _Chat()
      ..sessionId = 'one'
      ..messages = [entry(0, 'first reply')];
    await _mount(tester, chat);
    final history = find.byKey(const ValueKey('one'));
    final first = find.byType(MarkdownBody);
    expect(tester.getTopLeft(first).dy, inInclusiveRange(16, 28));
    expect(tester.getCenter(first).dy, lessThan(100));
    expect(tester.widget<CustomScrollView>(history).shrinkWrap, isFalse);
    chat.messages = [for (int i = 0; i < 500; i++) entry(i, 'Reply **$i**')];
    chat.update();
    await tester.pumpAndSettle();
    Finder row(String text) => find.byWidgetPredicate(
      (widget) => widget is MarkdownBody && widget.data == text,
    );
    expect(find.byType(MarkdownBody).evaluate().length, lessThan(25));
    expect(row('Reply **0**'), findsNothing);
    final old = tester.widget(row('Reply **498**'));
    chat.messages = [...chat.messages.take(499), entry(499, 'Updated reply')];
    chat.update();
    await tester.pumpAndSettle();
    expect(row('Updated reply'), findsOneWidget);
    expect(tester.widget(row('Reply **498**')), same(old));
    await tester.drag(history, const Offset(0, 420));
    await tester.pumpAndSettle();
    final visible = tester.widgetList<MarkdownBody>(find.byType(MarkdownBody));
    final label = visible
        .firstWhere((m) => (tester.getCenter(row(m.data)).dy - 300).abs() < 120)
        .data;
    expect(label, isNot('Updated reply'));
    final anchor = tester.getTopLeft(row(label));
    chat.messages = [...chat.messages, entry(500, 'new in the background')];
    chat.update();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row(label)).dy, closeTo(anchor.dy, 1));
    expect(find.byType(MarkdownBody).evaluate().length, lessThan(30));
  });

  testWidgets(
    'busy send stays in the composer until delivery, then animates once',
    (tester) async {
      sizeScreen(tester, const Size(320, 640));
      final chat = _Chat()..sessionId = 'one';
      addTearDown(chat.dispose);
      final api = chat.api as _Offline;
      api.pending = [
        {
          'type': 'user',
          'id': 'q',
          'delivery': 'queue',
          'payload': {'text': '再看一下手机布局'},
        },
      ];
      await tester.pumpWidget(
        previewApp(Scaffold(body: Conversation(chat: chat))),
      );
      await tester.pumpAndSettle();
      final original = tester.getSize(_key('mobile-composer'));
      chat
        ..busy = true
        ..update();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 320));
      await tester.tap(_key('chat-pill'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.enterText(_key('chat-input'), '再看一下手机布局');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      int frame = 0;
      Future<void> record(int frames) async {
        if (!const bool.fromEnvironment('RECORD_SEND')) return;
        for (var i = 0; i < frames; i++) {
          await capture(tester, 'send/${(frame++).toString().padLeft(3, '0')}');
          await tester.pump(const Duration(microseconds: 33333));
        }
      }

      await record(10);
      await tester.tap(_key('chat-submit'));
      await tester.pump();
      await record(30);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump(const Duration(milliseconds: 500));
      expect((api.posts.last.$2 as Map)['delivery'], 'queue');
      expect(find.byType(SnackBar), findsNothing);
      expect(_key('queue-badge'), findsOneWidget);
      expect(tester.getSize(_key('mobile-composer')), original);
      expect(find.text('再看一下手机布局'), findsNothing);
      await capture(tester, 'queue', scale: 2);
      await tester.tap(_key('queue-badge'));
      await tester.pump();
      await record(29);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('再看一下手机布局'), findsOneWidget);
      expect(find.text('撤回'), findsOneWidget);
      Navigator.of(tester.element(find.text('撤回'))).pop();
      await tester.pump();
      await record(21);
      await tester.pump(const Duration(milliseconds: 400));
      chat
        ..queued = []
        ..messages = [
          {
            'info': {'id': 'q', 'role': 'user'},
            'parts': [
              {'type': 'text', 'text': '再看一下手机布局'},
            ],
          },
        ]
        ..update();
      await tester.pump();
      await record(2);
      if (frame == 0) await tester.pump(const Duration(milliseconds: 80));
      double opacity() => tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.text('再看一下手机布局'),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;
      expect(opacity(), inExclusiveRange(0, 1));
      chat.update();
      await tester.pump();
      await record(28);
      await tester.pump(const Duration(milliseconds: 400));
      expect(opacity(), 1);
      expect(_key('queue-badge'), findsNothing);
      chat
        ..busy = false
        ..update();
      await tester.pumpAndSettle();
    },
  );
  testWidgets(
    'gateway models have distinct marks and controls roll on rapid changes',
    (tester) async {
      final chat = _Chat();
      chat.models = [
        for (final name in [
          'GPT-6.3 Astra Fast',
          'Claude Opus',
          'Gemini Flash',
          'DeepSeek V3',
        ])
          {
            'id': 'group/${name.toLowerCase()}',
            'name': name,
            'providerId': 'magpie',
            'providerName': 'Magpie',
            'variants': ['low', 'max'],
          },
      ];
      chat.setModel('magpie', chat.models.first['id']);
      await _mount(tester, chat, size: const Size(320, 640));
      Finder icon(String family) => find.byWidgetPredicate(
        (w) => w is OcIcon && w.name == 'model:$family',
      );
      expect(icon('openai'), findsOneWidget);
      await tester.tap(_key('chat-model'));
      await tester.pumpAndSettle();
      for (final family in ['claude', 'gemini', 'deepseek']) {
        expect(icon(family), findsOneWidget);
      }
      await tester.tap(find.text('Claude Opus'));
      await tester.pumpAndSettle();
      expect(icon('claude'), findsOneWidget);
      for (final control in ['chat-agent', 'chat-variant']) {
        await tester.tap(_key(control));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 55));
        final layers = find.descendant(
          of: _key(control),
          matching: find.byType(FractionalTranslation),
        );
        expect(layers, findsNWidgets(2));
        expect(
          tester.widget<FractionalTranslation>(layers.first).translation.dy,
          lessThan(0),
        );
        await tester.tap(_key(control));
        await tester.pumpAndSettle();
        expect(layers, findsOneWidget);
      }
      expect(chat.agent, 'build');
      expect(chat.variant, 'max');
    },
  );

  testWidgets('fenced Dart uses a code card and inline code stays inline', (
    tester,
  ) async {
    final chat = _Chat()
      ..sessionId = 'one'
      ..messages = [
        {
          'info': {'id': 'a', 'role': 'assistant'},
          'parts': [
            {
              'type': 'text',
              'text': 'Use `value`\n\n```dart\n  final value = 42;\n```',
            },
          ],
        },
      ];
    await _mount(tester, chat, size: const Size(320, 660));
    final card = tester.widget<CodeCard>(find.byType(CodeCard));
    expect(card.hint, 'dart');
    expect(card.text.trimRight(), '  final value = 42;');
  });
  testWidgets(
    'raw background shell envelopes fold, ordinary pasted text survives',
    (tester) async {
      const report =
          '<background-result kind="shell" id="sh_123" state="completed" command="echo "abc" > log.txt">\nresult line\n</background-result>';
      final chat = _Chat()
        ..sessionId = 'one'
        ..messages = [
          {
            'info': {'id': 's', 'role': 'synthetic'},
            'parts': [
              {'type': 'text', 'text': report},
            ],
          },
          {
            'info': {'id': 'u', 'role': 'user'},
            'parts': [
              {'type': 'text', 'text': report},
            ],
          },
        ];
      await _mount(tester, chat);
      expect(find.text(report), findsOneWidget);
      expect(find.textContaining('result line'), findsOneWidget);
      await tester.tap(find.text('Completed'));
      await tester.pumpAndSettle();
      expect(find.text('echo "abc" > log.txt'), findsOneWidget);
      final output = find.text('result line');
      expect(output, findsOneWidget);
      await tester.tap(find.text('Completed'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(output, findsOneWidget);
      await tester.pumpAndSettle();
      expect(output, findsNothing);
    },
  );

  testWidgets(
    'new session uses the mobile geometry, project heading and model controls',
    (tester) async {
      final chat = _Chat();
      await _mount(tester, chat);
      final box = tester.getRect(_key('mobile-composer'));
      expect(box.left, 12);
      expect(box.width, 366);
      expect(box.height, 84);
      expect(box.bottom, 760 - 16 - 16);
      expect(find.text('Plan, build, or ask'), findsOneWidget);
      expect(_key('chat-submit'), findsNothing);
      expect(find.text('trunk'), findsOneWidget);
      await tester.tap(find.text('Workspace?', findRichText: true));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sandbox'));
      await tester.pumpAndSettle();
      expect(chat.directory, '/sandbox');
      await tester.tap(_key('chat-model'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Large'));
      await tester.pumpAndSettle();
      expect(chat.modelId, 'Large');
      await tester.tap(_key('chat-agent'));
      await tester.pumpAndSettle();
      expect(chat.agent, 'plan');
      await tester.longPress(_key('chat-variant'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('high'));
      await tester.pumpAndSettle();
      expect(chat.variant, 'high');
    },
  );

  testWidgets('Chinese drafts survive failed sends and session changes', (
    tester,
  ) async {
    final chat = _Chat()..fail = true;
    await _mount(tester, chat, chinese: true, size: const Size(320, 540));
    expect(find.text('规划、构建或提问'), findsOneWidget);
    expect(find.text('探索代码库'), findsOneWidget);
    await _write(tester, '保留这段文字');
    expect(find.text('探索代码库'), findsNothing);
    expect(
      tester.getSize(_key('mobile-composer')).height,
      greaterThanOrEqualTo(136),
    );
    await tester.tap(_key('chat-submit'));
    await tester.pumpAndSettle();
    expect(find.text('保留这段文字'), findsOneWidget);
    chat
      ..sessionId = 'other'
      ..error = null
      ..fail = false
      ..update();
    await tester.pumpAndSettle();
    expect(find.text('保留这段文字'), findsNothing);
    chat.newChat('/work');
    await tester.pumpAndSettle();
    await tester.tap(_key('chat-submit'));
    await tester.pumpAndSettle();
    expect(chat.sent, ['保留这段文字']);
    expect(_key('chat-submit'), findsNothing);
  });

  testWidgets(
    'a starter uses the project prompt override and restores a failed first send',
    (tester) async {
      final chat = _Chat();
      final api = chat.api as _Offline;
      api.failPrompt = true;
      await _mount(tester, chat);
      await tester.tap(find.text('Explore the codebase'));
      await tester.pumpAndSettle();
      expect(api.posts.map((post) => post.$1), [
        '/api/session',
        '/api/session/received/synthetic',
        '/api/session/received/prompt',
      ]);
      expect((api.posts[1].$2 as _Row)['text'], 'Inspect the repository.');
      expect((api.posts[1].$2 as _Row)['resume'], false);
      expect(
        (api.posts.last.$2 as _Row)['text'],
        'Give me a high-level tour of this codebase.',
      );
      expect(chat.sessionId, 'received');
      expect(find.text('/explore'), findsOneWidget);
      chat.newChat('/work');
      await tester.pumpAndSettle();
      expect(find.text('/explore'), findsNothing);
    },
  );

  testWidgets(
    'navigation while creating a session never moves the draft to an unrelated chat',
    (tester) async {
      final chat = _Chat();
      final api = chat.api as _Offline;
      api.holdCreate = Completer<void>();
      await _mount(tester, chat);
      await tester.tap(find.text('Explore the codebase'));
      await tester.pumpAndSettle();
      expect(api.posts.single.$1, '/api/session');
      await chat.selectSession('unrelated', '/work');
      await tester.pumpAndSettle();
      api.holdCreate!.complete();
      await tester.pumpAndSettle();
      expect(chat.sessionId, 'unrelated');
      expect(api.posts, hasLength(1));
      expect(find.text('/explore'), findsNothing);
      chat.newChat('/work');
      await tester.pumpAndSettle();
      expect(find.text('/explore'), findsOneWidget);
    },
  );

  testWidgets(
    'a resizing scaffold consumes keyboard padding once and closing the IME folds the editor',
    (tester) async {
      final chat = _Chat();
      await _mount(tester, chat);
      await _write(tester, 'draft');
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(tester.getRect(_key('mobile-composer')).bottom, 468);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(_key('chat-pill'), findsOneWidget);
      expect(find.text('draft'), findsOneWidget);
      expect(tester.getRect(_key('mobile-composer')).bottom, 760 - 16 - 16);
    },
  );

  testWidgets(
    'empty focused goal reacts before the network and can be cancelled and retried',
    (tester) async {
      sizeScreen(tester, const Size(360, 784));
      final chat = _Chat()..sessionId = 'one';
      addTearDown(chat.dispose);
      final api = chat.api as _Offline;
      final delayed = Completer<_Row>();
      api.holdGoal = delayed;
      await tester.pumpWidget(
        previewApp(
          Scaffold(body: Conversation(chat: chat)),
          brightness: Brightness.light,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_key('chat-pill'));
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      final goal = _key('chat-goal');
      final input = _key('chat-input');
      final bounds = tester.getRect(_key('mobile-composer'));
      expect(tester.getSize(goal), const Size(44, 48));
      await tester.tapAt(tester.getBottomRight(goal) - const Offset(3, 3));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      expect(find.text('检查中…'), findsOneWidget);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      await tester.tap(goal);
      await tester.pumpAndSettle();
      expect(find.text('检查中…'), findsNothing);
      api.holdGoal = null;
      await tester.tap(goal);
      await tester.pumpAndSettle();
      delayed.complete({
        'metadata': {
          'openchamber': {
            'goal': {'status': 'active', 'objective': 'stale'},
          },
        },
      });
      await tester.pumpAndSettle();
      expect(find.text('stale'), findsNothing);
      expect(find.text('目标模式'), findsOneWidget);
      expect(tester.getRect(_key('mobile-composer')), bounds);
      expect(find.textContaining('输入目标'), findsOneWidget);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      await capture(tester, 'goal-armed', scale: 2);
      await tester.enterText(input, '补齐测试');
      await tester.pumpAndSettle();
      expect(find.text('4/5000'), findsOneWidget);
      await tester.tap(goal);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 85));
      expect(find.text('4/5000'), findsOneWidget);
      expect(tester.getRect(_key('mobile-composer')), bounds);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(
        find.descendant(of: goal, matching: find.byType(OcIcon)),
        findsNWidgets(2),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: goal, matching: find.byType(OcIcon)),
        findsOneWidget,
      );
      expect(find.text('目标模式'), findsNothing);
      expect(find.text('补齐测试'), findsOneWidget);
      expect(api.posts, isEmpty);
    },
  );
  testWidgets('goal checks never affect a different conversation', (
    tester,
  ) async {
    final chat = _Chat()..sessionId = 'one';
    final api = chat.api as _Offline;
    final delayed = Completer<_Row>();
    api.holdGoal = delayed;
    await _mount(tester, chat);
    await _write(tester, 'Original');
    await tester.tap(_key('chat-goal'));
    await tester.pump();
    chat.newChat();
    await tester.pumpAndSettle();
    await _write(tester, 'Other');
    await tester.tap(_key('chat-goal'));
    await tester.pumpAndSettle();
    delayed.completeError(TimeoutException('old request'));
    await tester.pumpAndSettle();
    expect(find.text('5/5000'), findsOneWidget);
    expect(find.byType(SnackBar), findsNothing);
  });
  testWidgets(
    'goal timeout leaves the draft available for a successful retry',
    (tester) async {
      final chat = _Chat()..sessionId = 'one';
      final api = chat.api as _Offline;
      final delayed = Completer<_Row>();
      api.holdGoal = delayed;
      await _mount(tester, chat);
      await _write(tester, 'Check the release');
      await tester.tap(_key('chat-goal'));
      await tester.pump();
      await tester.tap(_key('chat-submit'));
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.text('Check failed · Retry'), findsOneWidget);
      expect(_key('goal-retry').hitTestable(), findsOneWidget);
      expect(_key('chat-goal').hitTestable(), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
      expect(find.text('Check the release'), findsOneWidget);
      expect(api.posts, isEmpty);
      expect(chat.sent, isEmpty);
      api.holdGoal = null;
      await tester.tap(_key('chat-goal'));
      await tester.pumpAndSettle();
      delayed.complete({'metadata': {}});
      expect(_key('goal-retry'), findsNothing);
      expect(find.text('Goal mode'), findsOneWidget);
      await tester.tap(_key('chat-submit'));
      await tester.pumpAndSettle();
      final writes = api.posts.where(
        (post) => post.$1.endsWith('/compare-and-set'),
      );
      expect(
        writes.single.$1,
        '/api/openchamber/sessions/one/metadata/compare-and-set',
      );
      expect(
        (writes.single.$2 as _Row)['patch']['openchamber']['goal']['objective'],
        'Check the release',
      );
      expect(api.posts.last.$1, '/api/session/one/prompt');
      expect((api.posts.last.$2 as _Row)['text'], 'Check the release');
      expect(find.text('Goal mode'), findsNothing);
    },
  );
  testWidgets(
    'narrow goal controls honor reduced motion and preserve the counter',
    (tester) async {
      sizeScreen(tester, const Size(320, 620));
      final chat = _Chat()..sessionId = 'one';
      addTearDown(chat.dispose);
      final api = chat.api as _Offline;
      final delayed = Completer<_Row>();
      api.holdGoal = delayed;
      await tester.pumpWidget(
        previewApp(Scaffold(body: Conversation(chat: chat)), reduced: true),
      );
      await tester.pumpAndSettle();
      await _write(tester, '测试');
      await tester.tap(_key('chat-goal'));
      await tester.pumpAndSettle();
      expect(find.text('检查中…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      delayed.complete({'metadata': {}});
      await tester.pumpAndSettle();
      expect(find.text('2/5000'), findsOneWidget);
      await capture(tester, 'goal-narrow', scale: 2);
      chat
        ..busy = true
        ..update();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text('等待回复'), findsOneWidget);
      await tester.tap(_key('chat-submit'));
      await tester.pump();
      expect(api.posts, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );
  if (const bool.fromEnvironment('RECORD_GOAL')) {
    testWidgets('preview keyboard goal interaction', (tester) async {
      sizeScreen(tester, const Size(360, 784));
      final chat = _Chat()..sessionId = 'one';
      addTearDown(chat.dispose);
      chat.models.first.addAll({
        'name': 'GPT-6.3 Astra',
        'id': 'gpt-6.3-astra',
      });
      chat.setModel('local', 'gpt-6.3-astra');
      final delayed = Completer<_Row>();
      (chat.api as _Offline).holdGoal = delayed;
      await tester.pumpWidget(
        previewApp(
          Scaffold(body: Conversation(chat: chat)),
          brightness: Brightness.light,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(_key('chat-pill'));
      addTearDown(tester.view.resetViewInsets);
      tester.view.viewInsets = const FakeViewPadding(bottom: 270);
      await tester.pumpAndSettle();
      int frame = 0;
      Future<void> record(int frames) async {
        for (var i = 0; i < frames; i++) {
          await tester.pump(const Duration(microseconds: 33333));
          await capture(
            tester,
            'goal/${(frame++).toString().padLeft(3, '0')}',
            scale: 2,
          );
        }
      }

      await record(12);
      await tester.tap(_key('chat-goal'));
      await record(22);
      delayed.complete({'metadata': {}});
      await record(26);
      for (final text in ['检查', '检查手机', '检查手机布局']) {
        await tester.enterText(_key('chat-input'), text);
        await record(6);
      }
      await record(17);
      await tester.tap(_key('chat-goal'));
      await record(25);
      expect(find.text('检查手机布局'), findsOneWidget);
      expect(find.text('目标模式'), findsNothing);
    });
  }
  testWidgets(
    'existing goals open the manager and missing models explain the blocker',
    (tester) async {
      final chat = _Chat()..sessionId = 'one';
      final api = chat.api as _Offline;
      api.metadata = {
        'openchamber': {
          'goal': {'status': 'active', 'objective': 'Review the patch'},
        },
      };
      api.smallModel = false;
      await _mount(tester, chat);
      await _write(tester, 'Keep draft');
      await tester.tap(_key('chat-goal'));
      await tester.pumpAndSettle();
      expect(find.text('Session Goal'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      api.metadata = {};
      await tester.tap(_key('chat-goal'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Small Model'), findsOneWidget);
      expect(find.text('Keep draft'), findsOneWidget);
      api.smallModel = true;
      await tester.tap(_key('goal-retry'));
      await tester.pumpAndSettle();
      expect(find.text('Goal mode'), findsOneWidget);
      expect(find.text('Keep draft'), findsOneWidget);
      expect(api.posts, isEmpty);
    },
  );
  testWidgets(
    'a concurrent metadata change blocks the goal prompt and preserves the draft',
    (tester) async {
      final chat = _Chat();
      final api = chat.api as _Offline;
      api.conflict = true;
      await _mount(tester, chat);
      await _write(tester, 'Inspect the release');
      await tester.tap(_key('chat-goal'));
      await tester.pumpAndSettle();
      expect(find.text('19/5000'), findsOneWidget);
      await tester.tap(_key('chat-submit'));
      await tester.pumpAndSettle();
      expect(
        api.posts.last.$1,
        '/api/openchamber/sessions/received/metadata/compare-and-set',
      );
      final body = api.posts.last.$2 as _Row;
      expect(body['expected'], {'pinned': true});
      expect(
        body['patch']['openchamber']['goal']['objective'],
        'Inspect the release',
      );
      expect(api.posts.where((p) => p.$1.endsWith('/prompt')), isEmpty);
      expect(find.text('Inspect the release'), findsOneWidget);
    },
  );

  testWidgets(
    'server command and remote file selection preserve structured arguments',
    (tester) async {
      final chat = _Chat()..sessionId = 'one';
      await _mount(tester, chat);
      await _write(tester, '/rev');
      await tester.pump(const Duration(milliseconds: 165));
      await tester.pumpAndSettle();
      await tester.tap(find.text('/review'));
      await tester.pumpAndSettle();
      await tester.enterText(_key('chat-input'), '/review changes');
      await tester.pumpAndSettle();
      await tester.tap(_key('chat-submit'));
      await tester.pumpAndSettle();
      final post = (chat.api as _Offline).posts.last;
      expect(post.$1, '/api/session/one/command');
      expect(post.$2, {'name': 'review', 'text': 'changes'});
      await _write(tester, '@a');
      await tester.pump(const Duration(milliseconds: 165));
      await tester.pumpAndSettle();
      await tester.tap(find.text('@lib/a.dart'));
      await tester.pumpAndSettle();
      await tester.tap(_key('chat-submit'));
      await tester.pumpAndSettle();
      expect(chat.attachments.single['url'], 'file:///work/lib/a.dart');
    },
  );

  testWidgets('timing alone has no empty reasoning disclosure', (tester) async {
    final chat = _Chat()
      ..sessionId = 'one'
      ..messages = [
        {
          'info': {'id': 'a', 'role': 'assistant'},
          'parts': [
            {
              'id': 'r',
              'type': 'reasoning',
              'text': '{"timing":{"start":1000,"end":4000}}',
              'time': {'start': 1000, 'end': 4000},
            },
            {'id': 's', 'type': 'reasoning', 'text': 'Thinking…'},
            {'id': 't', 'type': 'reasoning', 'text': 'timing'},
            {
              'id': 'v',
              'type': 'reasoning',
              'text': '{"timing":{},"text":"Thinking…"}',
            },
          ],
        },
      ];
    await _mount(tester, chat, chinese: true, size: const Size(320, 660));
    expect(find.text('思考'), findsOneWidget);
    expect(find.text('3s'), findsOneWidget);
    expect(find.textContaining('timing'), findsNothing);
    final header = find
        .ancestor(of: find.text('思考'), matching: find.byType(InkWell))
        .first;
    expect(tester.widget<InkWell>(header).onTap, isNull);
    expect(find.byType(MarkdownBody), findsNothing);
  });

  testWidgets('reasoning stays open across stream updates and renders inline', (
    tester,
  ) async {
    sizeScreen(tester, const Size(360, 700));
    final part = <String, dynamic>{
      'id': 'r',
      'type': 'reasoning',
      'text': '> **检查返回手势**\n> \n> 对照左右两侧的预览效果。',
      'time': {'start': 1000},
    };
    final chat = _Chat()
      ..sessionId = 'one'
      ..busy = true
      ..messages = [
        {
          'info': {'id': 'u', 'role': 'user'},
          'parts': [
            {'type': 'text', 'text': '滑到一半松手，会直接退出吗？'},
          ],
        },
        {
          'info': {'id': 'a', 'role': 'assistant', 'modelID': 'Small'},
          'parts': [part],
        },
      ];
    addTearDown(chat.dispose);
    await tester.pumpWidget(
      previewApp(Scaffold(body: Conversation(chat: chat))),
    );
    await tester.pump(const Duration(milliseconds: 500));
    final thought = _key('r');
    final details = find.descendant(
      of: thought,
      matching: find.byType(MarkdownBody),
    );
    expect(find.text('思考中'), findsOneWidget);
    final collapsed = tester.getSize(thought).height;
    await tester.tap(find.text('思考中'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 65));
    final midway = tester.getSize(thought).height;
    await tester.pump(const Duration(milliseconds: 350));
    expect(midway, inExclusiveRange(collapsed, tester.getSize(thought).height));
    expect(
      tester.getTopLeft(details).dx - tester.getTopLeft(thought).dx,
      lessThan(28),
    );
    expect(tester.widget<MarkdownBody>(details).data, startsWith('**检查返回手势**'));
    await capture(tester, 'thought-stream', scale: 2);
    part['text'] = '检查动画的 timing 设置，确认取消时页面能回到原位。';
    part['time'] = {'start': 1000, 'end': 4300};
    chat.busy = false;
    chat.update();
    await tester.pumpAndSettle();
    expect(tester.widget<MarkdownBody>(details).data, contains('timing 设置'));
    expect(find.text('3s'), findsOneWidget);
    await capture(tester, 'thought-done', scale: 2);
    await tester.tap(find.text('思考'));
    await tester.pumpAndSettle();
    expect(details, findsNothing);
    expect(tester.getSize(thought).height, collapsed);
  });

  testWidgets(
    'tool disclosure and request priority work at small phone widths',
    (tester) async {
      final chat = _Chat()
        ..sessionId = 'one'
        ..messages = [
          {
            'info': {'id': 'u', 'role': 'user'},
            'parts': [
              {'type': 'text', 'text': 'What changed?'},
            ],
          },
          {
            'info': {'id': 'a', 'role': 'assistant', 'modelID': 'Small'},
            'parts': [
              {
                'type': 'tool',
                'tool': 'read',
                'state': {
                  'status': 'completed',
                  'title': 'Read file',
                  'output': 'file contents',
                },
              },
              {'type': 'text', 'text': '**Updated**\n\n- item'},
            ],
          },
        ];
      await _mount(tester, chat, size: const Size(320, 680));
      expect(find.byType(MarkdownBody), findsOneWidget);
      await tester.tap(find.text('Read file'));
      await tester.pumpAndSettle();
      expect(find.text('file contents'), findsOneWidget);
      chat
        ..permissions = [
          {
            'id': 'p',
            'permission': 'read',
            'patterns': ['lib/a.dart'],
          },
        ]
        ..questions = [
          {
            'id': 'q',
            'questions': [
              {
                'question': 'Select',
                'multiple': true,
                'options': [
                  {'label': 'One'},
                  {'label': 'Two'},
                ],
              },
              {'question': 'Type here', 'options': <_Row>[]},
            ],
          },
        ]
        ..update();
      await tester.pumpAndSettle();
      expect(find.text('Select'), findsNothing);
      expect(find.text('Always allow'), findsNothing);
      await tester.tap(find.text('Allow once'));
      await tester.pumpAndSettle();
      expect(chat.permission, 'p/once');
      await tester.tap(find.text('One'));
      await tester.tap(find.text('Two'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'Done');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Submit'));
      await tester.pumpAndSettle();
      expect(chat.answers, [
        ['One', 'Two'],
        ['Done'],
      ]);
    },
  );
}
