import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

part 'cipher.dart';
part 'streams.dart';
part 'wire.dart';

/// Contains only local descriptions and an optional relay/WebSocket close code.
/// Never include a URL, raw socket error, or host-provided reason in this error.
final class RelayException implements Exception {
  const RelayException._(this.message, {this.code, this.dispatched = false});

  final String message;
  final int? code;

  /// True once the request head was submitted to the channel. A write might
  /// have succeeded even if no response arrived. Do not automatically replay it.
  final bool dispatched;

  RelayException _afterDispatch() =>
      RelayException._(message, code: code, dispatched: true);

  @override
  String toString() => code == null ? message : '$message ($code)';
}

final class RelayResponse {
  const RelayResponse._(this.statusCode, this.headers, this.body);

  final int statusCode;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

abstract interface class RelaySocket {
  Stream<dynamic> get stream;
  void add(dynamic data);
  Future<void> close();
  bool get isOpen;
}

/// One pinned host and one multiplexed channel. Dial lazily and reconnect only
/// for new calls. Streams and requests never move between connections.
final class RelayTransport {
  RelayTransport({
    required String relayUrl,
    required String serverId,
    required Map<String, dynamic> hostEncPubJwk,
    String? grant,
    this.handshakeTimeout = const Duration(seconds: 30),
    this.requestTimeout = const Duration(seconds: 45),
    this.pingInterval = const Duration(seconds: 30),
    this.pongTimeout = const Duration(seconds: 15),
  }) : _url = _relayUrl(relayUrl, serverId, grant),
       _hostKey = {
         for (final k in ['kty', 'crv', 'x', 'y']) k: hostEncPubJwk[k],
       };

  final String _url;
  final Map<String, dynamic> _hostKey;
  final Duration handshakeTimeout, requestTimeout, pingInterval, pongTimeout;
  _Channel? _channel;
  bool _closed = false;

  static String _relayUrl(String url, String id, String? grant) {
    try {
      final uri = Uri.parse(url);
      if (!{'ws', 'wss'}.contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          id.isEmpty) {
        throw const FormatException();
      }
      return uri
          .removeFragment()
          .replace(
            queryParameters: {
              ...uri.queryParametersAll,
              'v': '1',
              'role': 'client',
              'serverId': id,
              'appId': 'openchamber',
              'appVersion': '2.12.0',
              'platform': 'android',
              if (grant != null && grant.isNotEmpty) 'grant': grant,
            },
          )
          .toString();
    } catch (_) {
      throw const RelayException._('Invalid relay address');
    }
  }

  static Map<String, String> _target(String value) {
    if (!value.startsWith('/') ||
        value.startsWith('//') ||
        value.contains(RegExp(r'[\r\n#\\]'))) {
      throw const RelayException._('Invalid relay request path');
    }
    final i = value.indexOf('?');
    return {
      'path': i < 0 ? value : value.substring(0, i),
      'query': i < 0 ? '' : value.substring(i + 1),
    };
  }

  Future<_Channel> _connect() async {
    if (_closed) throw const RelayException._('Relay transport closed');
    final channel = _channel ??= _Channel(this);
    await channel.ready.future;
    return channel;
  }

  /// [timeout] bounds the entire wait for a response head, including a shared
  /// handshake. A timed-out waiter cannot submit a late write when ready arrives.
  Future<RelayResponse> request(
    String method,
    String pathWithQuery, {
    required Map<String, String> headers,
    List<int>? body,
    Duration? timeout,
  }) async {
    final clock = Stopwatch()..start();
    final head = _jsonBytes({
      'method': method.toUpperCase(),
      ..._target(pathWithQuery),
      'headers': {
        for (final e in headers.entries) e.key.toLowerCase(): e.value,
        'x-openchamber-tunnel-accept-encoding': 'gzip',
      },
      'hasBody': body != null,
    });
    final bytes = body == null ? null : Uint8List.fromList(body);
    final budget = timeout ?? requestTimeout;
    const expired = RelayException._('Relay request timeout');
    final channel = await _connect().timeout(
      budget,
      onTimeout: () => throw expired,
    );
    final remaining = budget - clock.elapsed;
    if (remaining <= Duration.zero) throw expired;
    return _HttpExchange(
      channel,
      head,
      bytes,
      method.toUpperCase() == 'HEAD',
      remaining,
    ).opened.future;
  }

  Future<RelaySocket> socket(
    String pathWithQuery, {
    List<String> protocols = const [],
  }) async {
    final head = _jsonBytes({
      ..._target(pathWithQuery),
      if (protocols.isNotEmpty) 'protocols': protocols,
    });
    final channel = await _connect();
    return _SocketExchange(channel, head).opened.future;
  }

  void close() {
    if (_closed) return;
    _closed = true;
    _channel?.stop(const RelayException._('Relay transport closed'));
  }
}

Uint8List _jsonBytes(Map<String, dynamic> data) {
  final bytes = utf8.encode(jsonEncode(data));
  if (bytes.length > _maxPayload) {
    throw const RelayException._('Relay header too large');
  }
  return bytes;
}

final class _Channel {
  _Channel(this.owner) {
    _events.listen(_receive);
    _deadline = Timer(owner.handshakeTimeout, () {
      stop(const RelayException._('Relay handshake timeout'));
    });
    unawaited(_start());
  }

  final RelayTransport owner;
  final ready = Completer<void>();
  final streams = <int, _Exchange<dynamic>>{};
  final _events = ReceivePort();
  late final Timer _deadline;
  Isolate? _worker;
  SendPort? _commands;
  RelayException? _failure;
  int _next = 1;

  Future<void> _start() async {
    try {
      _worker = await Isolate.spawn<_WireOptions>(
        _runWire,
        (
          events: _events.sendPort,
          url: owner._url,
          hostKey: owner._hostKey,
          pingInterval: owner.pingInterval,
          pongTimeout: owner.pongTimeout,
        ),
        onExit: _events.sendPort,
        onError: _events.sendPort,
        debugName: 'OpenChamber Private Relay',
      );
      if (_failure != null && _commands == null) {
        _worker!.kill(priority: Isolate.immediate);
      }
    } catch (_) {
      stop(const RelayException._('Could not start relay connection'));
    }
  }

  int allocate() {
    final failure = _failure;
    if (failure != null) throw failure;
    if (_next > 0xffffffff) {
      const error = RelayException._('Relay stream IDs exhausted');
      stop(error);
      throw error;
    }
    final id = _next;
    _next += 2;
    return id;
  }

  void send(_Frame frame) {
    if (_failure == null) _commands!.send(frame);
  }

  void _receive(dynamic event) {
    if (_failure != null) return;
    switch (event) {
      case SendPort port:
        _commands = port;
      case true:
        _deadline.cancel();
        ready.complete();
      case int id:
        final stream = streams[id];
        if (stream is _HttpExchange) stream.upload();
        if (stream is _SocketExchange) stream.sent();
      case _Frame frame:
        final stream = streams[frame.id];
        // Late frames after cancellation still consumed an IV.
        if (stream == null) return;
        if (frame.type == _streamAbort) {
          stream.finish(const RelayException._('Relay stream aborted by host'));
          return;
        }
        try {
          stream.receive(frame);
        } catch (_) {
          stream.abort(const RelayException._('Invalid relay stream response'));
        }
      case RelayException error:
        stop(error);
      default:
        // Isolate exit or uncaught error. Never expose the VM error payload.
        stop(const RelayException._('Relay connection lost'));
    }
  }

  void stop(RelayException error) {
    if (_failure != null) return;
    _failure = error;
    if (owner._channel == this) owner._channel = null;
    _deadline.cancel();
    _events.close();
    if (_commands != null) {
      _commands!.send(null);
    } else {
      _worker?.kill(priority: Isolate.immediate);
    }
    if (!ready.isCompleted) ready.completeError(error);
    for (final stream in streams.values.toList()) {
      stream.finish(error);
    }
  }
}
