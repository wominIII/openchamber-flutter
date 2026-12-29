import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:openchamber_flutter/relay/transport.dart';
import 'package:pointycastle/export.dart';

// Synthetic fixture generated with OpenChamber 2.12.0 server/lib/relay/e2ee.ts
// on Node WebCrypto. This host key is only used by this loopback test server.
const _publicKey = {
  'kty': 'EC',
  'crv': 'P-256',
  'x': 't7SCz1KFdrHCCsX8d5EDCdIIpHWXjbsnPzAUJ6871r0',
  'y': 'jJzjdtzGaq5U2Oaittxx_7EekHOY9Gurx3IYufc2Q0g',
};
const _privateD = 'M3TUedgEHCNbzEs1SV4ILYKbIsbpF3YtcOsk4BNgFH4';

Uint8List _decode(String value) => base64Url.decode(base64Url.normalize(value));

final class _HostKeys {
  _HostKeys(Map hello) {
    final domain = ECCurve_secp256r1();
    final scalar = _decode(
      _privateD,
    ).fold(BigInt.zero, (n, b) => (n << 8) | BigInt.from(b));
    final public = hello['clientPubJwk'] as Map;
    final point = domain.curve.decodePoint([
      4,
      ..._decode(public['x']),
      ..._decode(public['y']),
    ]);
    final ecdh = ECDHBasicAgreement()..init(ECPrivateKey(scalar, domain));
    final secret = ecdh.calculateAgreement(ECPublicKey(point, domain));
    final hex = secret.toRadixString(16).padLeft(64, '0');
    final bytes = Uint8List.fromList([
      for (var i = 0; i < 64; i += 2)
        int.parse(hex.substring(i, i + 2), radix: 16),
    ]);
    final salt = _decode(hello['nonce']);
    expect(salt, hasLength(16));
    final hkdf = HKDFKeyDerivator(SHA256Digest())
      ..init(
        HkdfParameters(bytes, 64, salt, utf8.encode('openchamber-relay-v1')),
      );
    final raw = hkdf.process(Uint8List(0));
    fromClient = KeyParameter(raw.sublist(0, 32));
    toClient = KeyParameter(raw.sublist(32));
  }

  late final KeyParameter fromClient, toClient;

  Uint8List open(Uint8List packet) {
    final aes = GCMBlockCipher(AESEngine())
      ..init(false, ParametersWithIV(fromClient, packet.sublist(1, 13)));
    return aes.process(packet.sublist(13));
  }

  Uint8List seal(Uint8List iv, Uint8List plaintext) {
    final aes = GCMBlockCipher(AESEngine())
      ..init(true, ParametersWithIV(toClient, iv));
    return Uint8List.fromList([1, ...iv, ...aes.process(plaintext)]);
  }
}

final class _Packet {
  _Packet(Uint8List data)
    : type = data.first,
      id = ByteData.sublistView(data).getUint32(1),
      payload = data.sublist(5);
  final int type, id;
  final Uint8List payload;
  Map get json => jsonDecode(utf8.decode(payload)) as Map;
}

final class _Host {
  _Host(this.wire, this.messages, this.uri, this.hello)
    : keys = _HostKeys(hello);
  final WebSocket wire;
  final StreamIterator<dynamic> messages;
  final Uri uri;
  final Map hello;
  final _HostKeys keys;
  int _incoming = 0, _outgoing = 0;

  void ready() => wire.add('{"t":"ready","v":1}');

  Future<_Packet> next([int? type, int? id]) async {
    expect(await messages.moveNext(), isTrue);
    final packet = messages.current as Uint8List;
    expect(packet[0], 1);
    expect(ByteData.sublistView(packet).getUint64(5), ++_incoming);
    final frame = _Packet(keys.open(packet));
    if (type != null) expect(frame.type, type);
    if (id != null) expect(frame.id, id);
    return frame;
  }

  Uint8List encode(int type, int id, [List<int> data = const []]) {
    final plain = Uint8List(5 + data.length)..[0] = type;
    ByteData.sublistView(plain).setUint32(1, id);
    plain.setAll(5, data);
    final iv = Uint8List(12)..setAll(0, [90, 80, 70, 60]);
    ByteData.sublistView(iv).setUint64(4, ++_outgoing);
    return keys.seal(iv, plain);
  }

  void send(int type, int id, [List<int> data = const []]) =>
      wire.add(encode(type, id, data));
  void json(int type, int id, Map value) =>
      send(type, id, utf8.encode(jsonEncode(value)));
  void head(
    int id, {
    int status = 200,
    Map<String, String> headers = const {},
  }) => json(3, id, {'status': status, 'headers': headers});
}

final class _Fixture {
  _Fixture(this.server) : requests = StreamIterator(server);
  final HttpServer server;
  final StreamIterator<HttpRequest> requests;
  final hosts = <_Host>[];
  final transports = <RelayTransport>[];

  RelayTransport client({
    Map<String, dynamic> key = _publicKey,
    Duration handshake = const Duration(seconds: 8),
    Duration request = const Duration(seconds: 5),
    Duration ping = const Duration(seconds: 30),
    Duration pong = const Duration(seconds: 15),
  }) {
    final client = RelayTransport(
      relayUrl:
          'ws://127.0.0.1:${server.port}/relay?region=test&role=wrong&v=0',
      serverId: 'fixture',
      hostEncPubJwk: key,
      grant: 'test+grant/=',
      handshakeTimeout: handshake,
      requestTimeout: request,
      pingInterval: ping,
      pongTimeout: pong,
    );
    transports.add(client);
    return client;
  }

  Future<_Host> accept({bool ready = true}) async {
    expect(
      await requests.moveNext().timeout(const Duration(seconds: 5)),
      isTrue,
    );
    final req = requests.current;
    final wire = await WebSocketTransformer.upgrade(req);
    final messages = StreamIterator<dynamic>(wire);
    expect(await messages.moveNext(), isTrue);
    final hello = jsonDecode(messages.current) as Map;
    expect(hello.keys, unorderedEquals(['t', 'v', 'nonce', 'clientPubJwk']));
    expect(hello['t'], 'hello');
    expect(hello['v'], 1);
    expect(
      (hello['clientPubJwk'] as Map).keys,
      unorderedEquals(['kty', 'crv', 'x', 'y']),
    );
    final host = _Host(wire, messages, req.uri, hello);
    hosts.add(host);
    if (ready) host.ready();
    return host;
  }

  Future<void> close() async {
    for (final client in transports) {
      client.close();
    }
    for (final host in hosts) {
      await host.wire.close();
      await host.messages.cancel();
    }
    await requests.cancel();
    await server.close(force: true);
  }
}

void main() {
  late _Fixture fixture;
  setUp(() async {
    fixture = _Fixture(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
  });
  tearDown(() => fixture.close());

  test(
    'loopback host matches the official WebCrypto transcript in both directions',
    () {
      final keys = _HostKeys({
        'clientPubJwk': {
          'x': 'TkuJOz-n9xgg-ndrpVzXjF-fjZkbndIskWwTfGzqgAk',
          'y': '-LMIrt1wiJW02cubcbvd3I1Mo1mUHCBGfvRkQcF3n54',
        },
        'nonce': 'FWXk6THry98v5eIDwMZJsA',
      });
      final ping = _decode('AZUZt1EAAAAAAAAAAUGhMkt0lMnQD5c4TGdb9mBdpYi4-w');
      final pong = _decode('ASzQFNwAAAAAAAAAAf0D6nkNf0_wW5ExGBadG1YzSHoUYw');
      expect(
        keys.seal(ping.sublist(1, 13), Uint8List.fromList([11, 0, 0, 0, 0])),
        ping,
      );
      expect(keys.open(pong), [12, 0, 0, 0, 0]);
    },
  );

  test(
    'concurrent HTTP, empty and split uploads, SSE cancellation and gzip',
    () async {
      final client = fixture.client();
      final upload = Uint8List.fromList(List.generate(65537, (i) => i & 255));
      final post = client.request(
        'post',
        '/api/save?q=a%2Bb&tag=1&tag=2',
        headers: {'Authorization': 'Bearer fixture-only'},
        body: upload,
      );
      final events = client.request(
        'GET',
        '/api/event',
        headers: {'accept': 'text/event-stream'},
      );
      final empty = client.request(
        'PUT',
        '/api/empty',
        headers: const {},
        body: [],
      );
      final host = await fixture.accept();
      expect(host.uri.path, '/relay');
      expect(host.uri.queryParameters, {
        'v': '1',
        'role': 'client',
        'region': 'test',
        'serverId': 'fixture',
        'appId': 'openchamber',
        'appVersion': '2.12.0',
        'platform': 'android',
        'grant': 'test+grant/=',
      });
      final heads = <String, _Packet>{};
      final chunks = <int, List<Uint8List>>{};
      final ended = <int>{};
      while (ended.length < 3) {
        final packet = await host.next();
        switch (packet.type) {
          case 1:
            heads[packet.json['path']] = packet;
          case 2:
            (chunks[packet.id] ??= []).add(packet.payload);
          case 4:
            ended.add(packet.id);
          default:
            fail('Unexpected frame ${packet.type}');
        }
      }
      expect(ended, {1, 3, 5});
      final save = heads['/api/save']!,
          sse = heads['/api/event']!,
          put = heads['/api/empty']!;
      expect(save.json, {
        'method': 'POST',
        'path': '/api/save',
        'query': 'q=a%2Bb&tag=1&tag=2',
        'hasBody': true,
        'headers': {
          'authorization': 'Bearer fixture-only',
          'x-openchamber-tunnel-accept-encoding': 'gzip',
        },
      });
      expect(chunks[save.id]!.map((e) => e.length), [65526, 11]);
      expect(chunks[save.id]!.expand((e) => e), orderedEquals(upload));
      expect(sse.json['hasBody'], false);
      expect(chunks[sse.id], isNull);
      expect(put.json['hasBody'], true);
      expect(chunks[put.id]!.single, isEmpty);
      host.head(put.id, status: 204);
      expect(await (await empty).body.toList(), isEmpty);
      host.send(4, put.id);
      host.head(
        sse.id,
        headers: {'content-type': 'text/event-stream; charset=utf-8'},
      );
      host.send(2, sse.id, utf8.encode('data: first\n\n'));
      expect(utf8.decode(await (await events).body.first), 'data: first\n\n');
      await host.next(5, sse.id);
      host.send(2, sse.id, utf8.encode('late data'));
      host.head(
        save.id,
        status: 201,
        headers: {
          'x-openchamber-tunnel-content-encoding': 'gzip',
          'Content-Type': 'application/json',
        },
      );
      final zipped = gzip.encode(utf8.encode('{"saved":true}'));
      host.send(2, save.id, zipped.sublist(0, 5));
      host.send(2, save.id, zipped.sublist(5));
      host.send(4, save.id);
      final response = await post;
      expect(response.statusCode, 201);
      expect(response.headers, {'content-type': 'application/json'});
      expect(await utf8.decoder.bind(response.body).join(), '{"saved":true}');
    },
  );

  test(
    'WebSockets reassemble fragmented UTF-8 and binary data and cancel independently',
    () async {
      final client = fixture.client();
      final ws = client.socket(
        '/api/terminal/ws?tab=one%2Ftwo',
        protocols: ['terminal-v1'],
      );
      final host = await fixture.accept();
      final open = await host.next(6, 1);
      expect(open.json, {
        'path': '/api/terminal/ws',
        'query': 'tab=one%2Ftwo',
        'protocols': ['terminal-v1'],
      });
      host.json(7, 1, {'protocol': 'terminal-v1'});
      final socket = await ws;
      expect(socket.isOpen, isTrue);
      final messages = StreamIterator(socket.stream);
      socket.add('terminal input');
      socket.add(Uint8List(65530)..[65529] = 17);
      socket.add('');
      expect(utf8.decode((await host.next(8, 1)).payload), 'terminal input');
      expect((await host.next(0x89, 1)).payload, hasLength(65526));
      expect((await host.next(9, 1)).payload, [0, 0, 0, 17]);
      expect((await host.next(8, 1)).payload, isEmpty);
      final line = utf8.encode('你好');
      host.send(0x88, 1, line.sublist(0, 1));
      host.send(0x89, 1, [0, 1]);
      host.send(8, 1, line.sublist(1));
      host.send(9, 1, [255]);
      expect(await messages.moveNext(), isTrue);
      expect(messages.current, '你好');
      expect(await messages.moveNext(), isTrue);
      expect(messages.current, [0, 1, 255]);
      await messages.cancel();
      expect((await host.next(10, 1)).json, {'code': 1000, 'reason': ''});
      expect(socket.isOpen, isFalse);
      expect(() => socket.add('closed'), throwsA(isA<RelayException>()));
      await socket.close();
      final second = client.socket('/api/global/event/ws');
      expect((await host.next(6, 3)).json, {
        'path': '/api/global/event/ws',
        'query': '',
      });
      host.json(7, 3, {});
      final next = await second;
      host.json(10, 3, {'code': 1000, 'reason': 'finished'});
      await expectLater(next.stream, emitsDone);
      expect(next.isOpen, isFalse);
    },
  );

  test(
    'socket close drains queued messages, and cancellation drops unsent fragments',
    () async {
      final client = fixture.client();
      final opened = client.socket('/api/terminal/ws');
      final host = await fixture.accept();
      await host.next(6, 1);
      host.json(7, 1, {});
      final socket = await opened;
      socket.add('first');
      socket.add([1, 2, 3]);
      final closing = socket.close();
      expect(socket.isOpen, isFalse);
      expect(utf8.decode((await host.next(8, 1)).payload), 'first');
      expect((await host.next(9, 1)).payload, [1, 2, 3]);
      await host.next(10, 1);
      await closing;
      await expectLater(socket.stream, emitsDone);

      final second = client.socket('/api/terminal/ws');
      await host.next(6, 3);
      host.json(7, 3, {});
      final cancelled = await second;
      final subscription = cancelled.stream.listen(null);
      cancelled.add(Uint8List(65540));
      cancelled.add('drop');
      await subscription.cancel();
      await host.next(0x89, 3);
      await host.next(10, 3);
      expect(cancelled.isOpen, isFalse);
    },
  );

  test(
    'host abort and malformed response fail their streams without leaking remote messages',
    () async {
      final client = fixture.client();
      final refused = client.socket('/api/terminal/ws');
      final request = client.request('POST', '/api/save', headers: const {});
      final host = await fixture.accept();
      await host.next(6, 1);
      await host.next(1, 3);
      await host.next(4, 3);
      final error = throwsA(
        isA<RelayException>()
            .having((e) => e.dispatched, 'dispatched', isTrue)
            .having(
              (e) => e.toString(),
              'description',
              isNot(contains('test-secret')),
            ),
      );
      final failures = [
        expectLater(refused, error),
        expectLater(request, error),
      ];
      host.json(5, 1, {'reason': 'test-secret'});
      host.json(3, 3, {'headers': 'test-secret'});
      await Future.wait(failures);
      await host.next(5, 3);
      final health = client.request('GET', '/health', headers: const {});
      await host.next(1, 5);
      await host.next(4, 5);
      host.head(5, status: 204);
      expect((await health).statusCode, 204);
    },
  );

  test(
    'a dropped POST is never replayed and a new request gets fresh keys',
    () async {
      final client = fixture.client();
      final write = client.request(
        'POST',
        '/api/prompt',
        headers: const {},
        body: [1, 2, 3],
      );
      final host = await fixture.accept();
      expect((await host.next(1, 1)).json['method'], 'POST');
      expect((await host.next(2, 1)).payload, [1, 2, 3]);
      await host.next(4, 1);
      final failure = expectLater(
        write,
        throwsA(
          isA<RelayException>()
              .having((e) => e.dispatched, 'dispatched', isTrue)
              .having((e) => e.code, 'closure', 4008)
              .having(
                (e) => e.toString(),
                'description',
                isNot(contains('test-secret')),
              ),
        ),
      );
      await host.wire.close(4008, 'test-secret');
      await failure;
      final read = client.request('GET', '/health', headers: const {});
      final next = await fixture.accept();
      expect(
        next.hello['clientPubJwk'],
        isNot(equals(host.hello['clientPubJwk'])),
      );
      expect(next.hello['nonce'], isNot(host.hello['nonce']));
      expect((await next.next(1, 1)).json['method'], 'GET');
      await next.next(4, 1);
      next.head(1);
      next.send(4, 1);
      expect(await (await read).body.toList(), isEmpty);
    },
  );

  test(
    'retire before ready fails all waiters with the official code and a sanitized message',
    () async {
      final client = fixture.client();
      final failure = throwsA(
        isA<RelayException>()
            .having((e) => e.code, 'retire code', 4029)
            .having((e) => e.dispatched, 'dispatched', isFalse)
            .having(
              (e) => e.toString(),
              'description',
              isNot(contains('secret')),
            ),
      );
      final requests = [
        expectLater(
          client.request('GET', '/health', headers: const {}),
          failure,
        ),
        expectLater(client.socket('/api/terminal/ws'), failure),
      ];
      final host = await fixture.accept(ready: false);
      host.wire.add(
        jsonEncode({'type': 'relay-retire', 'code': 4029, 'reason': 'secret'}),
      );
      await Future.wait(requests);
    },
  );

  test(
    'host retirement after ready fails both an active event stream and terminal',
    () async {
      final client = fixture.client();
      final terminal = client.socket('/api/terminal/ws');
      final events = client.request('GET', '/api/event', headers: const {});
      final host = await fixture.accept();
      await host.next(6, 1);
      await host.next(1, 3);
      await host.next(4, 3);
      host.json(7, 1, {});
      host.head(3, headers: {'content-type': 'text/event-stream'});
      final ws = await terminal;
      final response = await events;
      final failure = emitsInOrder([
        emitsError(
          isA<RelayException>().having((e) => e.code, 'host away', 1012),
        ),
        emitsDone,
      ]);
      final done = [
        expectLater(ws.stream, failure),
        expectLater(response.body, failure),
      ];
      host.wire.add(
        jsonEncode({
          'type': 'relay-retire',
          'code': 1012,
          'reason': 'test-secret',
        }),
      );
      await Future.wait(done);
      expect(ws.isOpen, isFalse);
    },
  );

  test(
    'handshake retries the same hello and ignores duplicate ready',
    () async {
      final client = fixture.client();
      final result = client.request('GET', '/health', headers: const {});
      final host = await fixture.accept(ready: false);
      host.wire.add('unrecognized pre-handshake control message');
      expect(await host.messages.moveNext(), isTrue);
      expect(jsonDecode(host.messages.current), host.hello);
      host.ready();
      host.ready();
      await host.next(1, 1);
      await host.next(4, 1);
      host.head(1, status: 204);
      expect((await result).statusCode, 204);
    },
  );

  test(
    'handshake deadline and explicit shutdown reject waiters without dispatch',
    () async {
      final client = fixture.client(
        handshake: const Duration(milliseconds: 1000),
      );
      final failure = expectLater(
        client.request('POST', '/api/save', headers: const {}),
        throwsA(
          isA<RelayException>()
              .having((e) => e.dispatched, 'dispatched', isFalse)
              .having(
                (e) => e.message,
                'timeout',
                contains('handshake timeout'),
              ),
        ),
      );
      await fixture.accept(ready: false);
      await failure;
      final waiting = expectLater(
        client.socket('/api/terminal/ws'),
        throwsA(isA<RelayException>()),
      );
      await fixture.accept(ready: false);
      client.close();
      client.close();
      await waiting;
      await expectLater(
        client.request('GET', '/health', headers: const {}),
        throwsA(isA<RelayException>()),
      );
    },
  );

  test(
    'transport shutdown closes the underlying wire and settles active streams',
    () async {
      final client = fixture.client();
      final terminal = client.socket('/api/terminal/ws');
      final pending = client.request('GET', '/health', headers: const {});
      final host = await fixture.accept();
      await host.next(6, 1);
      await host.next(1, 3);
      await host.next(4, 3);
      host.json(7, 1, {});
      final socket = await terminal;
      final closed = [
        expectLater(
          socket.stream,
          emitsInOrder([emitsError(isA<RelayException>()), emitsDone]),
        ),
        expectLater(pending, throwsA(isA<RelayException>())),
      ];
      client.close();
      expect(socket.isOpen, isFalse);
      await Future.wait(closed);
      expect(await host.messages.moveNext(), isFalse);
      expect(host.wire.closeCode, 1000);
      await socket.close();
    },
  );

  test(
    'an HTTP upgrade failure never includes the URL, grant, or server reason',
    () async {
      final client = fixture.client();
      final failed = expectLater(
        client.request('GET', '/health', headers: const {}),
        throwsA(
          isA<RelayException>()
              .having((e) => e.dispatched, 'dispatched', isFalse)
              .having(
                (e) => e.toString(),
                'description',
                isNot(
                  anyOf(
                    contains('127.0.0.1'),
                    contains('grant'),
                    contains('secret'),
                  ),
                ),
              ),
        ),
      );
      expect(await fixture.requests.moveNext(), isTrue);
      final request = fixture.requests.current;
      request.response.statusCode = 403;
      request.response.reasonPhrase = 'secret';
      await request.response.close();
      await failed;
    },
  );

  test(
    'a timed-out write does not dispatch when a shared handshake completes late',
    () async {
      final client = fixture.client();
      final health = client.request('GET', '/health', headers: const {});
      final host = await fixture.accept(ready: false);
      await expectLater(
        client.request(
          'POST',
          '/api/save',
          headers: const {},
          body: [1],
          timeout: const Duration(milliseconds: 60),
        ),
        throwsA(
          isA<RelayException>().having(
            (e) => e.dispatched,
            'dispatched',
            isFalse,
          ),
        ),
      );
      host.ready();
      expect((await host.next(1, 1)).json['method'], 'GET');
      await host.next(4, 1);
      host.head(1, status: 204);
      expect((await health).statusCode, 204);
      host.send(11, 0);
      await host.next(12, 0);
    },
  );

  test(
    'stream deadline sends abort and leaves the other stream alive',
    () async {
      final client = fixture.client(request: const Duration(milliseconds: 400));
      final timeout = expectLater(
        client.socket('/api/terminal/ws'),
        throwsA(
          isA<RelayException>().having(
            (e) => e.message,
            'timeout',
            contains('timeout'),
          ),
        ),
      );
      final events = client.request('GET', '/api/event', headers: const {});
      final host = await fixture.accept();
      await host.next(6, 1);
      await host.next(1, 3);
      await host.next(4, 3);
      host.head(3, headers: {'content-type': 'text/event-stream'});
      final response = await events;
      await timeout;
      await host.next(5, 1);
      host.send(2, 3, [42]);
      host.send(4, 3);
      expect(await response.body.single, [42]);
    },
  );

  test(
    'encrypted heartbeat responds to ping and detects an unanswered probe',
    () async {
      final client = fixture.client(
        ping: const Duration(milliseconds: 250),
        pong: const Duration(milliseconds: 350),
      );
      final events = client.request('GET', '/api/event', headers: const {});
      final host = await fixture.accept();
      await host.next(1, 1);
      await host.next(4, 1);
      host.head(1, headers: {'content-type': 'text/event-stream'});
      final response = await events;
      final failed = expectLater(
        response.body,
        emitsInOrder([
          emitsError(
            isA<RelayException>().having(
              (e) => e.message,
              'timeout',
              contains('keepalive timeout'),
            ),
          ),
          emitsDone,
        ]),
      );
      host.send(11, 0);
      await host.next(12, 0);
      await host.next(11, 0);
      host.send(12, 0);
      await host.next(11, 0);
      await failed;
    },
  );

  for (final invalid in ['plaintext', 'unexpected counter', 'bad tag']) {
    test(
      '$invalid fails the whole channel and exposes no remote details',
      () async {
        final client = fixture.client();
        final matcher = throwsA(
          isA<RelayException>()
              .having((e) => e.code, 'channel failure', 1011)
              .having(
                (e) => e.toString(),
                'description',
                isNot(contains('secret')),
              ),
        );
        final results = [
          expectLater(
            client.request('GET', '/health', headers: const {}),
            matcher,
          ),
          expectLater(client.socket('/api/terminal/ws'), matcher),
        ];
        final host = await fixture.accept();
        await host.next(1, 1);
        await host.next(4, 1);
        await host.next(6, 3);
        switch (invalid) {
          case 'plaintext':
            host.wire.add('secret');
          case 'unexpected counter':
            host.encode(12, 0);
            host.send(12, 0);
          case 'bad tag':
            final packet = host.encode(12, 0);
            packet.last ^= 1;
            host.wire.add(packet);
        }
        await Future.wait(results);
      },
    );
  }

  test('invalid host public key is rejected before network dispatch', () async {
    final client = fixture.client(key: {..._publicKey, 'y': _publicKey['x']});
    await expectLater(
      client.request('GET', '/health', headers: const {}),
      throwsA(
        isA<RelayException>()
            .having((e) => e.dispatched, 'dispatched', isFalse)
            .having((e) => e.message, 'description', contains('host key')),
      ),
    );
    expect(fixture.hosts, isEmpty);
  });
}
