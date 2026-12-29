part of 'transport.dart';

const _maxPlaintext = 64 * 1024;
// Reserve the worst-case batch envelope even when batching is off, as in v1.
const _maxPayload = _maxPlaintext - 5 - 5;
const _maxMessage = 16 * 1024 * 1024;

const _httpRequest = 1,
    _httpBody = 2,
    _httpResponse = 3,
    _streamEnd = 4,
    _streamAbort = 5,
    _wsOpen = 6,
    _wsOpened = 7,
    _wsText = 8,
    _wsBinary = 9,
    _wsClose = 10,
    _ping = 11,
    _pong = 12;

final class _Frame {
  _Frame(this.type, this.id, [Uint8List? data, this.more = false])
    : data = data ?? Uint8List(0);

  final int type, id;
  final Uint8List data;
  final bool more;

  Uint8List encode() {
    if (data.length > _maxPayload) throw const FormatException();
    final bytes = Uint8List(5 + data.length)..[0] = type | (more ? 0x80 : 0);
    ByteData.sublistView(bytes).setUint32(1, id);
    bytes.setAll(5, data);
    return bytes;
  }

  factory _Frame.decode(Uint8List bytes) {
    if (bytes.length < 5 || bytes.length > 5 + _maxPayload) {
      throw const FormatException();
    }
    final type = bytes[0] & 0x7f;
    final more = (bytes[0] & 0x80) != 0;
    // DeliveryAck is upstream-only, and only applies with flow control.
    if (type < _httpRequest ||
        type > _pong ||
        (more && type != _wsText && type != _wsBinary)) {
      throw const FormatException();
    }
    return _Frame(
      type,
      ByteData.sublistView(bytes).getUint32(1),
      Uint8List.sublistView(bytes, 5),
      more,
    );
  }
}

typedef _WireOptions = ({
  SendPort events,
  String url,
  Map<String, dynamic> hostKey,
  Duration pingInterval,
  Duration pongTimeout,
});

// One isolate per live connection. Neither key agreement nor the per-frame
// PointyCastle work blocks Flutter's UI. All cipher state stays on this isolate.
void _runWire(_WireOptions options) async => _Wire(options).run();

final class _Wire {
  _Wire(this.options);

  final _WireOptions options;
  final _commands = ReceivePort();
  final _outgoing = StreamController<Object>();
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  late final _RelayCipher _cipher;
  Timer? _helloRetry, _heartbeat;
  bool _ready = false, _stopped = false;
  int _closeCode = WebSocketStatus.normalClosure;

  Future<void> run() async {
    options.events.send(_commands.sendPort);
    _commands.listen((message) {
      if (message is _Frame) {
        if (!_stopped) _outgoing.add(message);
      } else {
        _end();
      }
    });
    WebSocket? wire;
    try {
      try {
        _cipher = _RelayCipher.create(options.hostKey);
      } catch (_) {
        _end(const RelayException._('Invalid relay host key'));
        return;
      }
      wire = await WebSocket.connect(
        options.url,
        customClient: _client,
        compression: CompressionOptions.compressionOff,
      );
      if (_stopped) return;
      final socket = wire;
      socket.listen(
        _receive,
        onError: (Object _) =>
            _end(const RelayException._('Relay connection failed')),
        onDone: () => _end(
          RelayException._('Relay connection closed', code: socket.closeCode),
        ),
      );
      _outgoing.add(_cipher.hello);
      _helloRetry = Timer.periodic(const Duration(seconds: 1), (_) {
        _outgoing.add(_cipher.hello);
      });
      // addStream propagates socket backpressure to the generator. In particular,
      // never advance the IV counter for an upload still waiting in the queue.
      await socket.addStream(_send());
    } catch (_) {
      // Socket exceptions may contain the complete URL, including the grant.
      _end(const RelayException._('Relay connection failed'));
    } finally {
      _end(const RelayException._('Relay connection closed'));
      try {
        await wire?.close(_closeCode);
      } catch (_) {
        // An already closed socket needs no further cleanup.
      }
      Isolate.exit();
    }
  }

  Stream<dynamic> _send() async* {
    await for (final item in _outgoing.stream) {
      if (_stopped) break;
      if (item is String) {
        if (!_ready) yield item;
      } else if (item is _Frame) {
        yield _cipher.encrypt(item.encode());
        // A stream gets another data frame only after its last one has left the
        // generator. Control frames and other streams need not wait for a large
        // upload or a fragmented WebSocket message to finish.
        if (item.type == _httpBody ||
            item.type == _wsText ||
            item.type == _wsBinary) {
          options.events.send(item.id);
        }
      }
    }
  }

  void _receive(dynamic data) {
    if (_stopped) return;
    try {
      if (data is String) {
        Object? value;
        try {
          value = jsonDecode(data);
        } on FormatException {
          if (!_ready) return;
          rethrow;
        }
        if (value case {'type': 'relay-retire', 'code': int code}) {
          _end(RelayException._('Relay connection retired', code: code));
        } else if (value case {'t': 'ready', 'v': 1}) {
          if (_ready) return;
          _ready = true;
          _helloRetry?.cancel();
          _resetHeartbeat();
          options.events.send(true);
        } else if (_ready) {
          throw const FormatException();
        }
        return;
      }
      if (!_ready || data is! Uint8List) throw const FormatException();
      final frame = _Frame.decode(_cipher.decrypt(data));
      _resetHeartbeat();
      if (frame.type == _ping) {
        _outgoing.add(_Frame(_pong, frame.id));
      } else if (frame.type != _pong) {
        options.events.send(frame);
      }
    } catch (_) {
      _closeCode = WebSocketStatus.internalServerError;
      _end(const RelayException._('Invalid encrypted relay frame', code: 1011));
    }
  }

  void _resetHeartbeat() {
    _heartbeat?.cancel();
    _heartbeat = Timer(options.pingInterval, () {
      _outgoing.add(_Frame(_ping, 0));
      _heartbeat = Timer(options.pongTimeout, () {
        _end(const RelayException._('Relay keepalive timeout'));
      });
    });
  }

  void _end([RelayException? error]) {
    if (_stopped) return;
    _stopped = true;
    if (error != null) options.events.send(error);
    _helloRetry?.cancel();
    _heartbeat?.cancel();
    _commands.close();
    unawaited(_outgoing.close());
    _client.close(force: true);
    // A blocked TCP write may prevent addStream and close from resolving.
    Timer(const Duration(seconds: 3), () => Isolate.exit());
  }
}
