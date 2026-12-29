import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/api.dart';
import 'package:openchamber_flutter/chat_state.dart';
import 'package:openchamber_flutter/connection.dart';

class _Device extends MachineStore {
  @override
  Future<String> deviceId() async => 'client-id';
}

void main() {
  late HttpServer server;
  late String endpoint;
  late Connector connector;
  setUp(() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    endpoint = 'http://127.0.0.1:${server.port}';
    connector = Connector(_Device());
  });
  tearDown(() => server.close(force: true));

  test(
    'normalizes server and rejects URL credentials and reserved headers',
    () {
      expect(
        normalizeUrl('localhost:2606/root/?x=1#frag'),
        'http://localhost:2606/root',
      );
      for (final url in [
        'ftp://localhost',
        'http://private@localhost',
        'abc def',
        '',
      ]) {
        expect(() => Machine(url), throwsFormatException);
      }
      for (final header in [
        'Authorization',
        'HOST',
        'upgrade',
        'content-length',
      ]) {
        expect(
          () => Machine(endpoint, headers: {header: 'a'}),
          throwsFormatException,
        );
      }
      expect(
        () => proxyHeaders({'x-auth': 'test\r\ninvalid'}),
        throwsFormatException,
      );
    },
  );

  test(
    'password unlock persists only the issued client token and authenticates',
    () async {
      final seen = <String>[];
      server.listen((request) async {
        final res = request.response;
        final path = request.uri.path;
        seen.add('${request.method} $path');
        expect(request.headers.value('x-test'), 'proxy');
        if (path == '/health') {
          expect(request.headers.value('authorization'), isNull);
          res.write('{"serverId":"studio"}');
        } else if (request.method == 'POST') {
          final payload = jsonDecode(await utf8.decoder.bind(request).join());
          expect(payload['password'], 'only-this-once');
          expect(payload['dedupeKey'], 'mobile:client-id');
          expect(payload['issueClientToken'], isTrue);
          res.write('{"clientToken":"issued"}');
        } else if (request.headers.value('authorization') == 'Bearer issued') {
          res.write('{"authenticated":true}');
        } else {
          res.statusCode = 401;
        }
        await res.close();
      });
      final target = Machine(endpoint, headers: {'X-Test': 'proxy'});
      await expectLater(
        connector.connect(target),
        throwsA(isA<NeedsPassword>()),
      );
      final unlocked = await connector.connect(
        target,
        password: 'only-this-once',
      );
      expect(unlocked.serverId, 'studio');
      expect(jsonEncode(unlocked.toJson()), isNot(contains('only-this-once')));
      final reconnect = await connector.connect(
        Machine.fromJson(unlocked.toJson()),
      );
      expect(reconnect.token, 'issued');
      expect(seen, [
        'GET /health',
        'GET /auth/session',
        'GET /health',
        'POST /auth/session',
        'GET /health',
        'GET /auth/session',
      ]);
    },
  );

  test(
    'stops before sending client credentials to a changed identity or redirect',
    () async {
      var visits = 0;
      server.listen((request) async {
        visits++;
        final res = request.response;
        if (request.uri.path == '/health') {
          res.write('{"serverId":"other"}');
        } else {
          res.statusCode = 302;
          res.headers.set(HttpHeaders.locationHeader, '$endpoint/another-host');
        }
        await res.close();
      });
      await expectLater(
        connector.connect(
          Machine(endpoint, token: 'token', serverId: 'pinned'),
        ),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
      );
      final api = OcApi(endpoint, token: 'token');
      addTearDown(api.close);
      await expectLater(
        api.get('/redirect'),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 302)),
      );
      expect(visits, 2);
    },
  );

  test('direct QR payloads v2 and v3, redeem and expiration', () async {
    final payload = base64Url
        .encode(
          utf8.encode(
            jsonEncode({
              'v': 2,
              'pairingId': 'p',
              'secret': 's',
              'serverId': 'studio',
              'candidates': [
                {'type': 'lan', 'url': endpoint},
              ],
            }),
          ),
        )
        .replaceAll('=', '');
    final old = Pairing.parse('openchamber://connect?v=2&p=$payload');
    expect(old.candidates.single.serverId, 'studio');
    final compact = 'openchamber://connect?v=3&i=p&s=s&l=1!$endpoint&n=Studio';
    expect(() => Pairing.parse('$compact&e=1'), throwsFormatException);
    final current = Pairing.parse(compact);
    expect(current.candidates.single.url, endpoint);
    server.listen((request) async {
      if (request.uri.path == '/health') {
        request.response.write('{"serverId":"studio"}');
      } else {
        expect(request.uri.path, '/api/client-auth/pairing/redeem');
        final payload = jsonDecode(await utf8.decoder.bind(request).join());
        expect(payload['pairingId'], 'p');
        expect(payload['secret'], 's');
        request.response.write('{"clientToken":"paired"}');
      }
      await request.response.close();
    });
    expect((await connector.scan(current)).token, 'paired');
  });

  const hostX = 'xIOYUeBs-MF8XOBNkZxIzp0cQ6_lDccWJn0KqIkFj5M';
  const hostY = 'Jggfz-VSaEUh1omyaGEMnoJIKbvI721jdb8fYiZS9tY';
  const hostKey = 'AsSDmFHgbPjBfFzgTZGcSM6dHEOv5Q3HFiZ9CqiJBY-T';
  const prefix = 'openchamber://connect?v=3&i=example&s=one-time&r=host~';
  test(
    'cloud QR versions pin the same server and keep temporary data out of storage',
    () {
      final parsed = Pairing.parse('$prefix$hostKey~~short-grant');
      final relay = parsed.candidates.single;
      expect(relay.viaRelay, isTrue);
      expect(relay.relay!.url, 'wss://relay.openchamber.dev/ws');
      expect(relay.relay!.grant, 'short-grant');
      expect(relay.relay!.publicKey, {
        'kty': 'EC',
        'crv': 'P-256',
        'x': hostX,
        'y': hostY,
      });
      final alternate = Pairing.parse(
        '${prefix}u.$hostX.$hostY~0~~wss://relay.example/ws',
      );
      expect(alternate.candidates.single.relay!.url, 'wss://relay.example/ws');
      final json = jsonEncode(relay.authenticated('issued').toJson());
      expect(json, isNot(contains('short-grant')));
      expect(json, isNot(contains('one-time')));
      final restored = Machine.fromJson(jsonDecode(json));
      expect(restored.relay!.publicKey, relay.relay!.publicKey);
      expect(restored.sameMachine(alternate.candidates.single), isTrue);
      expect(restored.token, 'issued');
      final legacy = Machine.fromJson({
        'url': endpoint,
        'token': 'prior',
        'label': 'Desk',
      });
      expect(legacy.directUrls, [endpoint]);
      expect(legacy.token, 'prior');
      expect(legacy.relay, isNull);
    },
  );

  test('route refresh accepts LAN changes only from the pinned host', () {
    final device = Pairing.parse(
      '$prefix$hostKey&l=http://old.local&t=https://t.example',
    ).candidates.last.authenticated('issued');
    const candidates = [
      {'type': 'lan', 'url': 'http://new.local/'},
      {'type': 'lan', 'url': 'http://new.local'},
      {'type': 'lan', 'url': 'http://private@wrong.local'},
      {'type': 'tunnel', 'url': 'https://other.example'},
      {'type': 'relay', 'relayUrl': 'wss://other.example'},
    ];
    expect(
      device.withCandidates({'serverId': 'wrong', 'candidates': candidates}),
      same(device),
    );
    final next = device.withCandidates({
      'serverId': 'host',
      'candidates': candidates,
    });
    expect(next.viaRelay, isTrue);
    expect(next.relay, same(device.relay));
    expect(next.directUrls, ['http://new.local', 'https://t.example']);
    expect(next.token, 'issued');
  });

  test('rejects incomplete, conflicting or malformed relay QR data', () {
    for (final bad in [
      '',
      'bad',
      'u.$hostX.$hostX',
      'u.$hostY.',
      '$hostKey&r=other~$hostKey',
      '$hostKey&s=duplicate',
      '$hostKey~invalid',
      '$hostKey~~~http://wrong',
      '$hostKey~~~wss://token@relay.example/ws',
    ]) {
      expect(() => Pairing.parse('$prefix$bad'), throwsFormatException);
    }
    final relay = Pairing.parse('$prefix$hostKey').candidates.single.relay!;
    final raw = jsonEncode({
      'v': 2,
      'pairingId': 'p',
      'secret': 's',
      'serverId': 'wrong',
      'candidates': [
        {'type': 'relay', ...relay.toJson()},
      ],
    });
    expect(
      () => Pairing.parse(
        'openchamber://connect?v=2&p=${base64Url.encode(utf8.encode(raw))}',
      ),
      throwsFormatException,
    );
  });

  test(
    'hybrid QR retains both routes and never repeats a rejected redemption',
    () async {
      var requests = 0;
      server.listen((req) async {
        requests++;
        if (req.uri.path == '/health') {
          req.response.write('{"serverId":"host"}');
        } else {
          expect(req.uri.path, '/api/client-auth/pairing/redeem');
          req.response.statusCode = 409;
        }
        await req.response.close();
      });
      final qr = Pairing.parse(
        '$prefix$hostKey~~~ws://127.0.0.1:1/ws&l=$endpoint',
      );
      expect(qr.candidates.map((m) => m.url), [endpoint, 'relay://host']);
      expect(qr.candidates.first.relay, isNotNull);
      expect(qr.candidates.last.directUrls, [endpoint]);
      await expectLater(
        connector.scan(qr),
        throwsA(isA<ApiException>().having((e) => e.status, 'status', 409)),
      );
      expect(requests, 2);
    },
  );

  test(
    'base path, Unicode project header, raw file, and multi-line SSE',
    () async {
      const folder = '/测试/app 1';
      server.listen((request) async {
        final res = request.response;
        if (request.uri.path == '/base/api/fs/read') {
          expect(request.uri.queryParameters['directory'], folder);
          expect(
            request.headers.value('x-opencode-directory'),
            Uri.encodeComponent(folder),
          );
          res.headers.contentType = ContentType.text;
          res.write('{"text":1}');
        } else {
          res.headers.set('Content-Type', 'text/event-stream');
          res.write(': keepalive\r\ndata: a\r\ndata: b\r\n\r\ndata:c\n\n');
        }
        await res.close();
      });
      final api = OcApi('$endpoint/base');
      addTearDown(api.close);
      expect(
        await api.get('/api/fs/read', query: {'directory': folder}),
        '{"text":1}',
      );
      expect(await api.events('/api/global/event').toList(), ['a\nb', 'c']);
    },
  );

  const live = String.fromEnvironment('OC_READONLY_SERVER');
  if (live.isNotEmpty) {
    test(
      'read-only compatibility with the local OpenChamber instance',
      () async {
        final connected = await connector.connect(Machine(live));
        final state = ChatState(connected.open());
        addTearDown(() {
          state.dispose();
          state.api.close();
        });
        await state.init();
        expect(state.error == null, isTrue);
        expect(state.models.isNotEmpty, isTrue);
        expect(state.agents.isNotEmpty, isTrue);
        expect(
          state.sessions.any(
            (s) => s['id'] is String && s['directory'] is String,
          ),
          isTrue,
        );
      },
    );
  }
}
