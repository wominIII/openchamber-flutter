import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/api.dart';
import 'package:openchamber_flutter/chat_state.dart';
import 'package:openchamber_flutter/task_capsule.dart';

typedef Json = Map<String, dynamic>;
typedef Request = ({
  String method,
  String path,
  Object? body,
  Map<String, String>? query,
});

class FakeApi implements OcApi {
  FakeApi({this.legacy = false});

  @override
  bool get viaRelay => false;

  final bool legacy;
  final stream = StreamController<String>();
  final calls = <Request>[];
  Object? Function(Request)? mockResponse;

  static const path = '/work';
  static const session = {
    'id': 'ses_1',
    'title': 'Example',
    'location': {'directory': path},
    'model': {'providerID': 'example', 'id': 'one', 'variant': 'fast'},
    'time': {'created': 1, 'updated': 100},
  };
  static const model = {
    'id': 'one',
    'providerID': 'example',
    'name': 'One',
    'variants': [
      {'id': 'fast'},
    ],
  };

  dynamic _request(
    String method,
    String path,
    Object? body,
    Map<String, String>? query,
  ) {
    final call = (method: method, path: path, body: body, query: query);
    calls.add(call);
    final custom = mockResponse?.call(call);
    if (custom != null) return custom;
    if (method == 'POST' && path == '/api/session') {
      return legacy
          ? {...session, 'id': 'ses_new'}
          : {
              'data': {...session, 'id': 'ses_new'},
            };
    }
    if (method != 'GET') return true;
    if (path == '/api/session') {
      return legacy
          ? [session]
          : {
              'data': [session],
              'cursor': <String, dynamic>{},
              'nodes': [
                {
                  'id': 'm1',
                  'projects': [
                    {
                      'name': 'Remote',
                      'path': '/physical',
                      'directory': '/nodes/m1:key',
                    },
                  ],
                },
              ],
            };
    }
    if (path == '/api/config/settings') {
      return {
        'projects': [
          {'id': 'p1', 'path': FakeApi.path, 'label': 'Work'},
        ],
        'activeProjectId': 'p1',
      };
    }
    if (path == '/api/location') return {'directory': FakeApi.path};
    if (path == '/api/provider') {
      return legacy
          ? {
              'connected': ['example'],
              'all': [
                {
                  'id': 'example',
                  'name': 'Provider',
                  'models': {
                    'one': {
                      'name': 'One',
                      'variants': {'fast': {}},
                    },
                  },
                },
              ],
            }
          : {
              'data': [
                {'id': 'example', 'name': 'Provider'},
              ],
            };
    }
    if (path == '/api/model') {
      return {
        'data': [model],
      };
    }
    if (path == '/api/model/default') return {'data': model};
    if (path == '/api/agent') {
      return {
        'data': [
          {'id': 'build', 'name': 'Build', 'description': 'Main'},
          {'id': 'helper', 'name': 'Helper', 'mode': 'subagent'},
        ],
      };
    }
    if (path.endsWith('/message')) {
      if (legacy) {
        return [
          {
            'info': {
              'id': 'msg_1',
              'role': 'user',
              'time': {'created': 10},
            },
            'parts': [
              {'type': 'text', 'text': 'Old'},
            ],
          },
        ];
      }
      if (query?['cursor'] == 'earlier') {
        return {
          'data': [
            {
              'id': 'msg_0',
              'type': 'user',
              'text': 'Early',
              'time': {'created': 2},
            },
          ],
          'cursor': {'next': null},
        };
      }
      return {
        'data': [
          {
            'id': 'msg_2',
            'type': 'assistant',
            'time': {'created': 20},
            'content': [
              {'type': 'reasoning', 'text': 'Think'},
              {'type': 'text', 'text': 'Hi'},
            ],
          },
          {
            'id': 'msg_1',
            'type': 'user',
            'text': 'Late',
            'time': {'created': 10},
          },
        ],
        'cursor': {'next': 'earlier'},
      };
    }
    if (path.startsWith('/api/session/ses_')) {
      final record = {...session, 'id': path.split('/').last};
      return legacy ? record : {'data': record};
    }
    if (path == '/api/session/active' || path == '/api/session/status') {
      return {'data': {}};
    }
    return {'data': []};
  }

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async =>
      _request('GET', path, null, query);

  @override
  Future<dynamic> post(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async => _request('POST', path, body, query);

  @override
  Future<dynamic> patch(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async => _request('PATCH', path, body, query);

  @override
  Future<dynamic> delete(
    String path, {
    Object? body,
    Map<String, String>? query,
  }) async => _request('DELETE', path, body, query);

  @override
  Future<OcSocket> socket(String path, {Map<String, String>? query}) async =>
      throw const HttpException('HTTP 404');

  @override
  Stream<String> events(String path, {Map<String, String>? query}) =>
      stream.stream;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  Future<void> emit(
    String type,
    Json data, {
    String? id,
    bool legacy = false,
  }) async {
    stream.add(
      jsonEncode({
        'type': type,
        'id': ?id,
        legacy ? 'properties' : 'data': data,
      }),
    );
    await Future<void>.delayed(Duration.zero);
  }

  List<Request> get writes =>
      calls.where((call) => call.method != 'GET').toList();
}

List<String> messageIds(ChatState state) => [
  for (final message in state.messages)
    (message['info'] as Map)['id'] as String,
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeApi api;
  late ChatState chat;
  Future<void> start({bool legacy = false}) async {
    api = FakeApi(legacy: legacy);
    chat = ChatState(api);
    await chat.init();
  }

  tearDown(() async {
    chat.dispose();
    await api.stream.close();
  });

  List<String?> watchCapsule() {
    final capsule = TaskCapsule()..chinese = true;
    final calls = <String?>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = TaskCapsule.channel;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'update');
      final map = call.arguments as Map;
      expect(map.keys, unorderedEquals(['stage', 'zh']));
      expect(map['zh'], isTrue);
      calls.add(map['stage'] as String?);
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    chat.addListener(() => capsule.sync(chat));
    return calls;
  }

  test(
    'capsule follows local activity without leaking prompt, tool or answer text',
    () async {
      await start();
      final calls = watchCapsule();
      await chat.selectSession('ses_1', '/work');
      const session = {'sessionID': 'ses_1'};
      const step = {...session, 'assistantMessageID': 'msg_live'};
      await api.emit('session.execution.started', session);
      await api.emit('session.execution.succeeded', session);
      expect(calls, isEmpty);
      await chat.send('private prompt');
      await api.emit('session.step.started', {
        ...step,
        'started': DateTime.now().millisecondsSinceEpoch + 1,
      });
      await api.emit('session.reasoning.delta', {
        ...step,
        'delta': 'private reasoning',
      });
      await api.emit('session.tool.called', {
        ...step,
        'id': 'tool1',
        'input': {'path': '/private'},
      });
      await api.emit('permission.asked', {
        ...session,
        'id': 'perm1',
        'action': 'read',
        'resources': ['secret'],
      });
      await chat.replyPermission('perm1', 'once');
      await api.emit('form.created', {
        'form': {
          ...session,
          'id': 'ask1',
          'title': 'Personal',
          'fields': [
            {'key': 'ok', 'type': 'boolean'},
          ],
        },
      });
      await chat.replyQuestion('ask1', [
        ['是'],
      ]);
      expect(chat.questions, isEmpty);
      for (var i = 0; i < 20; i++) {
        await api.emit('session.text.delta', {
          ...step,
          'delta': 'private answer $i',
        });
      }
      await api.emit('upstream-unavailable', {});
      await api.emit('ready', {});
      await api.emit('session.execution.succeeded', session);
      expect(calls, [
        'working',
        'thinking',
        'tools',
        'permission',
        'tools',
        'question',
        'tools',
        'writing',
        'reconnecting',
        'writing',
        null,
      ]);
      expect(chat.locallyStarted, isFalse);
    },
  );

  test(
    'capsule starts during session creation and a late response cannot resurrect it',
    () async {
      await start();
      final calls = watchCapsule();
      final create = Completer<Object>();
      api.mockResponse = (request) =>
          request.method == 'POST' && request.path == '/api/session'
          ? create.future
          : null;
      final pending = chat.send('start then background');
      expect(calls, ['working']);
      await chat.stop();
      expect(chat.locallyStarted, isFalse);
      create.complete({'data': FakeApi.session});
      await pending;
      expect(calls, ['working', null]);
      expect(chat.sessionId, isNull);
      expect(api.writes.length, 1);
    },
  );

  test(
    'capsule closes on stop, failed send or navigation and excludes queued work',
    () async {
      await start();
      final calls = watchCapsule();
      await chat.selectSession('ses_1', '/work');
      const session = {'sessionID': 'ses_1'};
      const route = '/api/session/ses_1/command';
      await chat.submitCustomPrompt(
        route,
        query: {},
        body: {'delivery': 'queue'},
      );
      await api.emit('session.execution.started', session);
      await api.emit('session.execution.succeeded', session);
      expect(calls, isEmpty);
      await chat.submitCustomPrompt(route, query: {}, body: {'name': 'fix'});
      expect(chat.busy, isFalse);
      expect(calls, isEmpty);
      await api.emit('session.execution.started', session);
      await chat.stop();
      expect(calls, ['working', null]);
      await chat.send('second task');
      chat.newChat();
      expect(calls, ['working', null, 'working', null]);
      await chat.selectSession('ses_1', '/work');
      api.mockResponse = (request) {
        if (request.path.endsWith('/prompt') || request.path == route) {
          throw const HttpException('disconnected');
        }
        return null;
      };
      await expectLater(
        chat.submitCustomPrompt(route, query: {}, body: {'name': 'fix'}),
        throwsA(isA<HttpException>()),
      );
      expect(chat.locallyStarted, isFalse);
      await api.emit('session.execution.started', session);
      await api.emit('session.execution.succeeded', session);
      await chat.send('third task');
      expect(calls, ['working', null, 'working', null, 'working', null]);
      expect(chat.locallyStarted, isFalse);
    },
  );

  test(
    'v2 projects and transcript, scoped cursor and model normalization',
    () async {
      await start();
      expect(chat.directory, '/work');
      expect(chat.projects.map((p) => p['path']), ['/work', '/nodes/m1:key']);
      expect(chat.sessions.single['directory'], '/work');
      expect(chat.models.single['providerName'], 'Provider');
      expect(chat.agents.map((a) => a['id']), ['build']);
      await chat.selectSession('ses_1', '/work');
      expect(chat.title, 'Example');
      expect(chat.variants, ['fast']);
      expect(chat.variant, 'fast');
      expect(messageIds(chat), ['msg_1', 'msg_2']);
      expect(
        chat.messages.last['parts'],
        contains(containsPair('id', 'msg_2:text:0')),
      );
      await chat.loadOlderMessages();
      expect(messageIds(chat), ['msg_0', 'msg_1', 'msg_2']);
      expect(chat.hasOlderMessages, false);
      expect(api.calls.last.query, {
        'directory': '/work',
        'limit': '60',
        'cursor': 'earlier',
      });
    },
  );

  test(
    'v2 creates on first send and uses prompt, interrupt, patch contracts',
    () async {
      await start();
      chat.newChat('/work');
      await chat.send(
        'Hello',
        files: [
          {
            'type': 'file',
            'mime': 'text/plain',
            'filename': 'note.txt',
            'url': 'data:text/plain;base64,YQ==',
          },
        ],
      );
      expect(chat.error, isNull);
      expect(chat.sessionId, 'ses_new');
      expect(api.writes.map((r) => r.path), [
        '/api/session',
        '/api/session/ses_new/prompt',
      ]);
      expect(
        api.writes.first.body,
        containsPair('location', {'directory': '/work'}),
      );
      expect(
        api.writes.last.body,
        containsPair('files', [
          {'uri': 'data:text/plain;base64,YQ==', 'name': 'note.txt'},
        ]),
      );
      expect(
        (api.writes.last.body as Map)['id'],
        matches(RegExp(r'^msg_[0-9a-f]{12}[A-Za-z0-9]{14}$')),
      );
      await chat.stop();
      await chat.rename('ses_new', 'Renamed');
      expect(chat.title, 'Renamed');
      await chat.archive('ses_new');
      expect(chat.sessionId, isNull);
      expect(api.writes.map((r) => r.path).skip(2), [
        '/api/session/ses_new/interrupt',
        '/api/session/ses_new',
        '/api/session/ses_new',
      ]);
      expect(api.writes.last.body, {'archived': true});
    },
  );

  test('queued messages remain outside the timeline until delivered', () async {
    await start();
    await chat.selectSession('ses_1', '/work');
    final before = messageIds(chat);
    Map<String, dynamic> pending(String id) => {
      'sessionID': 'ses_1',
      'inboxID': id,
      'item': {
        'id': id,
        'type': 'user',
        'delivery': 'queue',
        'payload': {'text': 'next $id'},
      },
    };
    await api.emit('session.inbox.enqueued', pending('m1'));
    await api.emit('session.inbox.enqueued', pending('m2'));
    expect(messageIds(chat), before);
    expect(chat.queued.length, 2);
    final stale = Completer<List<dynamic>>();
    api.mockResponse = (req) => req.path.endsWith('/inbox')
        ? stale.future
        : req.method == 'DELETE'
        ? true
        : null;
    final read = chat.refreshQueue();
    await api.emit('session.inbox.delivered', {
      'sessionID': 'ses_1',
      'inboxID': 'm1',
    });
    stale.complete([pending('m1')['item']]);
    await read;
    expect(chat.queued.single['id'], 'm2');
    expect(messageIds(chat).where((v) => v == 'm1').length, 1);
    expect(chat.messages.last['parts'].first['text'], 'next m1');
    await chat.cancelQueued('m2');
    expect(api.writes.last.path, '/api/session/ses_1/inbox/m2');
    expect(chat.queued, isEmpty);
    await api.emit('session.inbox.enqueued', pending('m3'));
    chat.newChat();
    expect(chat.queued, isEmpty);
  });
  test(
    'v2 streams deltas, handles permissions and maps form labels to values',
    () async {
      await start();
      await chat.selectSession('ses_1', '/work');
      await api.emit('session.step.started', {
        'sessionID': 'ses_1',
        'assistantMessageID': 'msg_live',
        'started': 30,
      });
      await api.emit('session.text.delta', {
        'sessionID': 'ses_1',
        'assistantMessageID': 'msg_live',
        'ordinal': 0,
        'delta': 'Hello',
      }, id: 'event-1');
      await api.emit('session.text.delta', {
        'sessionID': 'ses_1',
        'assistantMessageID': 'msg_live',
        'ordinal': 0,
        'delta': 'Hello',
      }, id: 'event-1');
      expect(chat.busy, true);
      expect(
        chat.messages.last['parts'],
        contains(containsPair('text', 'Hello')),
      );
      await api.emit('permission.asked', {
        'sessionID': 'ses_1',
        'id': 'perm_1',
        'action': 'read',
        'resources': ['example'],
      });
      await chat.replyPermission('perm_1', 'once');
      expect(
        api.writes.last.path,
        '/api/session/ses_1/permission/perm_1/reply',
      );
      expect(api.writes.last.body, {'decision': 'once'});
      await api.emit('form.created', {
        'form': {
          'sessionID': 'ses_1',
          'id': 'form_1',
          'title': 'Pick',
          'fields': [
            {
              'key': 'colour',
              'type': 'multiselect',
              'options': [
                {'label': 'Blue', 'value': 'b'},
                {'label': 'Green', 'value': 'g'},
              ],
            },
            {'key': 'proceed', 'type': 'boolean'},
          ],
        },
      });
      expect(chat.questions.length, 1);
      await chat.replyQuestion('form_1', [
        ['Blue', 'Green'],
        ['是'],
      ]);
      expect(api.writes.last.path, '/api/session/ses_1/form/form_1/reply');
      expect(api.writes.last.body, {
        'answer': {
          'colour': ['b', 'g'],
          'proceed': true,
        },
      });
      expect(chat.permissions, isEmpty);
      expect(chat.questions, isEmpty);
      await api.emit('session.execution.succeeded', {'sessionID': 'ses_1'});
      expect(chat.busy, false);
    },
  );

  test('legacy endpoints, wire format and errors stay observable', () async {
    await start(legacy: true);
    await chat.selectSession('ses_1', '/work');
    expect(messageIds(chat), ['msg_1']);
    await chat.send('Old prompt');
    expect(api.writes.last.path, '/api/session/ses_1/prompt_async');
    expect(
      api.writes.last.body,
      containsPair('parts', [
        {'type': 'text', 'text': 'Old prompt'},
      ]),
    );
    await api.emit('question.asked', {
      'sessionID': 'ses_1',
      'id': 'q1',
      'questions': <Object>[],
    }, legacy: true);
    await chat.rejectQuestion('q1');
    expect(api.writes.last.path, '/api/question/q1/reject');
    await chat.stop();
    expect(api.writes.last.path, '/api/session/ses_1/abort');
    api.mockResponse = (request) {
      if (request.method == 'PATCH') throw const HttpException('HTTP 500');
      return null;
    };
    await chat.rename('ses_1', 'Should not apply');
    expect(chat.error, contains('500'));
    expect(chat.title, 'Example');
  });

  test(
    'a late history request cannot replace the selected transcript',
    () async {
      await start();
      final late = Completer<Json>();
      api.mockResponse = (request) =>
          request.path == '/api/session/ses_late/message' ? late.future : null;
      final old = chat.selectSession('ses_late', '/work');
      await chat.selectSession('ses_1', '/work');
      late.complete({
        'data': [
          {'id': 'wrong', 'type': 'user', 'text': 'Wrong'},
        ],
      });
      await old;
      expect(chat.sessionId, 'ses_1');
      expect(messageIds(chat), ['msg_1', 'msg_2']);
    },
  );
}
