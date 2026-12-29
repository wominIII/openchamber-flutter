import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/api.dart';
import 'package:openchamber_flutter/back_navigation.dart';
import 'package:openchamber_flutter/design.dart';
import 'package:openchamber_flutter/workspace.dart';

import 'support/back.dart';

class _WorkspaceApi extends OcApi {
  _WorkspaceApi() : super('http://127.0.0.1:80');

  final calls = <(String, Map<String, String>?)>[];
  final writes = <(String, Object?)>[];
  bool noteAdded = false;

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    calls.add((path, query));
    if (path == '/api/openchamber/received-pages') {
      return {
        'pages': [
          {'title': 'Incoming page', 'receivedId': 'rx/1', 'createdAt': 7},
        ],
      };
    }
    if (path == '/api/openchamber/share-pages/sent') {
      return {
        'pages': [
          {
            'title': 'Shared plan',
            'sessionId': 'session',
            'callId': 'call',
            'createdAt': 5,
          },
        ],
      };
    }
    if (path == '/api/openchamber/received-pages/rx%2F1') {
      return {
        'source': {'format': 'message', 'text': 'Test body'},
      };
    }
    if (path == '/api/openchamber/sessions/session/share-pages/call') {
      return {
        'plan': [
          {'title': 'Read the notes'},
        ],
      };
    }
    if (path == '/api/git/status') {
      return {
        'current': 'main',
        'isClean': false,
        'files': [
          {'path': 'src/demo.dart', 'index': ' ', 'working_dir': 'M'},
        ],
      };
    }
    if (path == '/api/session/example') return {'title': 'Example'};
    if (path == '/api/session-todos/example') {
      return {
        'state': 'ready',
        'todos': [
          {'content': 'Verify real data', 'status': 'pending'},
        ],
      };
    }
    if (path == '/api/git/diff') {
      return {'diff': '@@ -1 +1 @@\n-before\n+after\n'};
    }
    if (path == '/api/fs/list') {
      return {
        'entries': [
          if (query?['path'] == '/workspace')
            {'name': 'src', 'path': '/workspace/src', 'isDirectory': true}
          else
            {
              'name': 'demo.dart',
              'path': '/workspace/src/demo.dart',
              'isDirectory': false,
            },
        ],
      };
    }
    if (path == '/api/fs/search') {
      return {
        'files': [
          {'name': 'demo.dart', 'path': '/workspace/src/demo.dart'},
        ],
      };
    }
    if (path == '/api/fs/read') return 'const value = 42;\n';
    if (path == '/api/config/settings') {
      return {
        'projects': [
          {'id': 'project', 'path': '/workspace'},
        ],
      };
    }
    if (path.startsWith('/api/project-context/')) {
      return {
        'notes': [
          if (noteAdded) {'id': 'new-note', 'body': 'New project note'},
        ],
        'todos': [],
        'plans': [],
      };
    }
    if (path == '/api/terminal/sessions') return {'sessions': []};
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async {
    writes.add((path, body));
    if (path.endsWith('/notes')) noteAdded = true;
    return {'success': true};
  }
}

Future<void> _open(
  WidgetTester tester,
  _WorkspaceApi api, {
  Brightness brightness = Brightness.light,
  VoidCallback? onClose,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ocTheme(brightness),
      home: Scaffold(
        body: WorkspacePage(
          api: api,
          directory: '/workspace',
          sessionId: 'example',
          onClose: onClose ?? () {},
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tapLabel(WidgetTester tester, String text) async {
  await tester.tap(find.bySemanticsLabel(text).first);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'predictive back leaves a file, then its folder, then the workspace',
    (tester) async {
      final api = _WorkspaceApi();
      addTearDown(api.close);
      final nav = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ocTheme(Brightness.dark),
          home: const Scaffold(body: Text('Conversation')),
        ),
      );
      nav.currentState!.push(
        OcPageRoute(
          transitionDuration: const Duration(milliseconds: 250),
          reverseTransitionDuration: const Duration(milliseconds: 250),
          transitionsBuilder: (_, _, _, page) => page,
          pageBuilder: (context, _, _) => WorkspacePage(
            api: api,
            directory: '/workspace',
            sessionId: 'example',
            onClose: () => Navigator.pop(context),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await _tapLabel(tester, 'Files');
      await tester.tap(find.text('src'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('demo.dart'));
      await tester.pumpAndSettle();
      final code = find.text('const value = 42;');
      final position = tester.getTopLeft(code);
      await backDrag(tester, right: true);
      expect(tester.getTopLeft(code).dx, lessThan(position.dx));
      await backFinish(tester, commit: false);
      expect(tester.getTopLeft(code), position);
      await backDrag(tester);
      await backFinish(tester, commit: true);
      expect(code, findsNothing);
      expect(find.text('demo.dart'), findsOneWidget);
      await backDrag(tester);
      await backFinish(tester, commit: true);
      expect(find.text('src'), findsOneWidget);
      await backDrag(tester, right: true);
      await backFinish(tester, commit: true);
      expect(find.byType(WorkspacePage), findsNothing);
      expect(find.text('Conversation'), findsOneWidget);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets(
    'shared pages reads both directions and filters without writing',
    (tester) async {
      final api = _WorkspaceApi();
      addTearDown(api.close);
      await _open(tester, api);
      await _tapLabel(tester, 'Shared pages');
      expect(find.text('Shared plan'), findsOneWidget);
      await tester.tap(find.text('Incoming page'));
      await tester.pumpAndSettle();
      expect(find.text('Test body'), findsOneWidget);
      await _tapLabel(tester, 'Back');
      await tester.tap(find.text('Sent').first);
      await tester.pumpAndSettle();
      expect(find.text('Incoming page'), findsNothing);
      await tester.tap(find.text('Shared plan'));
      await tester.pumpAndSettle();
      expect(find.text('1. Read the notes'), findsOneWidget);
      expect(api.writes, isEmpty);
    },
  );

  testWidgets('defaults to status, loads Git and shows actual patch', (
    tester,
  ) async {
    final api = _WorkspaceApi();
    addTearDown(api.close);
    var closed = false;
    await _open(
      tester,
      api,
      brightness: Brightness.dark,
      onClose: () => closed = true,
    );
    expect(find.text('Work status'), findsOneWidget);
    expect(find.text('main'), findsOneWidget);
    expect(
      api.calls.any((call) => call.$1 == '/api/session-todos/example'),
      isTrue,
    );
    expect(api.calls.any((call) => call.$1 == '/api/fs/list'), isFalse);
    await _tapLabel(tester, 'Git');
    expect(find.text('Unstaged changes'), findsOneWidget);
    await tester.tap(find.text('demo.dart'));
    await tester.pumpAndSettle();
    expect(find.text('+after'), findsOneWidget);
    expect(
      api.calls.any(
        (call) =>
            call.$1 == '/api/git/diff' &&
            call.$2?['directory'] == '/workspace' &&
            call.$2?['path'] == 'src/demo.dart' &&
            call.$2?['staged'] == 'false',
      ),
      isTrue,
    );
    await _tapLabel(tester, 'Back');
    expect(find.text('Unstaged changes'), findsOneWidget);
    await _tapLabel(tester, 'Close');
    expect(closed, isTrue);
    expect(api.writes, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'lists nested files, searches and reads using the original root',
    (tester) async {
      final api = _WorkspaceApi();
      addTearDown(api.close);
      await _open(tester, api);
      await _tapLabel(tester, 'Files');
      await tester.tap(find.text('src'));
      await tester.pumpAndSettle();
      expect(find.text('demo.dart'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'de');
      await tester.pump(const Duration(milliseconds: 260));
      await tester.pumpAndSettle();
      expect(
        api.calls.any(
          (call) =>
              call.$1 == '/api/fs/search' &&
              call.$2?['directory'] == '/workspace/src',
        ),
        isTrue,
      );
      await tester.tap(find.text('demo.dart'));
      await tester.pumpAndSettle();
      expect(find.text('const value = 42;'), findsOneWidget);
      expect(
        api.calls.any(
          (call) =>
              call.$1 == '/api/fs/read' &&
              call.$2?['directory'] == '/workspace' &&
              call.$2?['path'] == '/workspace/src/demo.dart',
        ),
        isTrue,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('saves a project note and does not create terminal on tab open', (
    tester,
  ) async {
    final api = _WorkspaceApi();
    addTearDown(api.close);
    await _open(tester, api);
    await _tapLabel(tester, 'Terminal');
    expect(find.text('New terminal'), findsOneWidget);
    expect(
      api.calls.any((call) => call.$1 == '/api/terminal/sessions'),
      isTrue,
    );
    expect(api.writes, isEmpty);
    await _tapLabel(tester, 'Project knowledge');
    await tester.tap(find.text('Add a note'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'New project note');
    await tester.pump(); // Rebuild the Save button after validating the text.
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('New project note'), findsOneWidget);
    final id = base64Url.encode(utf8.encode('/workspace')).replaceAll('=', '');
    expect(api.writes.single.$1, '/api/project-context/path_$id/notes');
    expect(api.writes.single.$2, {
      'body': 'New project note',
      'source': 'manual',
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
