import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/api.dart';
import 'package:openchamber_flutter/connection.dart';

const _fixtureDir = String.fromEnvironment('OC_RELAY_FIXTURE_DIR');

class _TestStore extends MachineStore {
  @override
  Future<String> deviceId() async => 'test-device';
}

Future<Pairing> _startHost({String? lan}) async {
  final source = await File('test/support/relay_fixture.mjs').readAsString();
  final host = await Process.start('node', [
    '--import',
    'tsx',
    '--input-type=module',
    '-e',
    source,
    ?lan,
  ], workingDirectory: _fixtureDir);
  final errors = host.stderr.transform(utf8.decoder).join();
  addTearDown(() async {
    await host.stdin.close();
    await host.exitCode.timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        host.kill();
        return -1;
      },
    );
    expect(await errors, isEmpty);
  });
  final route = await host.stdout
      .transform(utf8.decoder)
      .transform(const LineSplitter())
      .first
      .timeout(const Duration(seconds: 8));
  expect(Uri.parse(route).queryParameters['v'], lan == null ? '2' : '3');
  return Pairing.parse(route);
}

void main() {
  if (_fixtureDir.isEmpty) return;
  final connector = Connector(_TestStore());
  for (final mixed in [false, true]) {
    test('OpenChamber upstream relay ${mixed ? 'v3 LAN fallback' : 'v2 only'}: '
        'pair, multiplex, stream, upgrade and reconnect', () async {
      String? lan;
      var visits = 0;
      if (mixed) {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        addTearDown(() => server.close(force: true));
        server.listen((req) async {
          visits++;
          expect(req.uri.path, '/health');
          expect(req.headers.value('authorization'), isNull);
          req.response.write('{"serverId":"different-machine"}');
          await req.response.close();
        });
        lan = 'http://127.0.0.1:${server.port}';
      }
      final pairing = await _startHost(lan: lan);
      final result = await connector.establish(
        pairing.candidates.first,
        pairing: pairing,
      );
      final api = result.api;
      addTearDown(api.close);
      expect(api.viaRelay, isTrue);
      expect(result.machine.label, 'Studio');
      final saved = jsonEncode(result.machine.toJson());
      expect(saved, isNot(contains('fixture-secret')));
      expect(saved, isNot(contains('transient-')));
      final events = api.events('/api/global/event').toList();
      final items = await Future.wait([
        for (var i = 0; i < 5; i++)
          api.get('/api/session', query: {'directory': '/测试 $i'}),
      ]);
      for (final (i, item) in items.indexed) {
        expect(item['directory'], '/测试 $i');
      }
      expect(await events, ['流式\n消息', 'done']);
      await expectLater(
        api.get('/api/not-found'),
        throwsA(
          isA<ApiException>().having((e) => e.status, 'HTTP status', 404),
        ),
      );
      for (final path in ['/api/global/event/ws', '/api/terminal/ws']) {
        final ws = await api.socket(path, query: {'id': 'test'});
        expect(ws.isOpen, isTrue);
        final echoed = ws.stream
            .take(2)
            .toList()
            .timeout(const Duration(seconds: 6));
        ws.add('测试');
        ws.add(<int>[0, 41, 255]);
        expect(await echoed, [
          '测试',
          [0, 41, 255],
        ]);
        await ws.close();
      }
      expect(await api.get('/api/stats'), {
        'redeems': 1,
        'sessions': 0,
        'issued': 2,
        'connections': 1,
      });
      api.close();
      final restored = await connector.establish(
        Machine.fromJson(jsonDecode(saved)),
      );
      addTearDown(restored.api.close);
      expect(await restored.api.get('/api/stats'), {
        'redeems': 1,
        'sessions': 1,
        'issued': 2,
        'connections': 2,
      });
      expect(visits, mixed ? 2 : 0);
    }, timeout: const Timeout(Duration(seconds: 45)));
  }
  test(
    'a lost LAN connection never replays a write and routes the next read over relay',
    () async {
      final lan = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      lan.listen((req) async {
        req.response.write(
          req.uri.path == '/health'
              ? '{"serverId":"fixture"}'
              : '{"authenticated":true}',
        );
        await req.response.close();
      });
      final pairing = await _startHost(lan: 'http://127.0.0.1:${lan.port}');
      final session = await connector.establish(
        pairing.candidates.first.authenticated('fixture-credential'),
      );
      final api = session.api;
      addTearDown(api.close);
      expect(api.viaRelay, isFalse);
      await lan.close(force: true);
      await expectLater(
        api.post('/auth/url-token'),
        throwsA(isA<IOException>()),
      );
      expect(api.viaRelay, isFalse);
      expect(await api.get('/api/stats'), {
        'redeems': 0,
        'issued': 0,
        'sessions': 0,
        'connections': 1,
      });
      expect(api.viaRelay, isTrue);
    },
  );
}
