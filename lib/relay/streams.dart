part of 'transport.dart';

// A stalled listener must not stall other streams or buffer unbounded data.
final class _Output<T> {
  _Output(void Function() cancel)
    : _controller = StreamController<(T, int)>(onCancel: cancel);

  final StreamController<(T, int)> _controller;
  int _pending = 0;

  late final stream = _controller.stream.map((event) {
    _pending -= event.$2;
    return event.$1;
  });

  bool add(T data, int length) {
    final size = max(length, 64);
    if (_pending + size > _maxMessage) return false;
    _pending += size;
    _controller.add((data, size));
    return true;
  }

  void finish(RelayException? error) {
    if (error != null) _controller.addError(error);
    unawaited(_controller.close());
  }
}

abstract class _Exchange<T> {
  _Exchange(this.channel, [Duration? initialTimeout])
    : id = channel.allocate() {
    channel.streams[id] = this;
    refreshTimeout(initialTimeout);
  }

  final _Channel channel;
  final int id;
  final opened = Completer<T>();
  Timer? _timer;
  bool finished = false;

  void refreshTimeout([Duration? remaining]) {
    _timer?.cancel();
    _timer = Timer(remaining ?? channel.owner.requestTimeout, () {
      abort(const RelayException._('Relay stream timeout'));
    });
  }

  void receive(_Frame frame);
  void endOutput(RelayException? error);

  void abort([RelayException? error]) {
    if (finished) return;
    channel.send(_Frame(_streamAbort, id, _jsonBytes({'reason': 'aborted'})));
    finish(error);
  }

  void finish([RelayException? error]) {
    if (finished) return;
    finished = true;
    channel.streams.remove(id);
    _timer?.cancel();
    if (opened.isCompleted) {
      endOutput(error?._afterDispatch());
    } else {
      opened.completeError(
        (error ?? const RelayException._('Relay stream ended before opening'))
            ._afterDispatch(),
      );
    }
  }
}

final class _HttpExchange extends _Exchange<RelayResponse> {
  _HttpExchange(
    super.channel,
    Uint8List head,
    this._body,
    this._headOnly,
    super.initialTimeout,
  ) {
    channel.send(_Frame(_httpRequest, id, head));
    upload();
  }

  Uint8List? _body;
  int _offset = 0;
  final bool _headOnly;
  bool _events = false;
  late final _output = _Output<List<int>>(abort);

  void upload() {
    final body = _body;
    if (body == null) {
      channel.send(_Frame(_streamEnd, id));
      return;
    }
    // An explicit empty body still needs one empty HttpBody frame.
    final end = min(_offset + _maxPayload, body.length);
    channel.send(_Frame(_httpBody, id, body.sublist(_offset, end)));
    _offset = end;
    if (end == body.length) _body = null;
  }

  @override
  void receive(_Frame frame) {
    switch (frame.type) {
      case _httpResponse:
        if (opened.isCompleted) throw const FormatException();
        final head = jsonDecode(utf8.decode(frame.data)) as Map;
        final status = head['status'] as int;
        if (status < 100 || status > 599) throw const FormatException();
        final headers = <String, String>{
          for (final entry in (head['headers'] as Map).entries)
            (entry.key as String).toLowerCase(): entry.value as String,
        };
        final encoding = headers.remove(
          'x-openchamber-tunnel-content-encoding',
        );
        _events =
            headers['content-type']?.split(';').first.trim().toLowerCase() ==
            'text/event-stream';
        if (_events) {
          // Idle event streams remain alive via the channel heartbeat.
          _timer?.cancel();
        } else {
          refreshTimeout();
        }
        final empty =
            _headOnly || status == 204 || status == 205 || status == 304;
        var stream = _output.stream;
        if (!empty && encoding == 'gzip') {
          stream = gzip.decoder.bind(stream).handleError((Object error) {
            if (error is RelayException) throw error;
            throw const RelayException._(
              'Invalid compressed relay response',
              dispatched: true,
            );
          });
        }
        opened.complete(
          RelayResponse._(status, Map.unmodifiable(headers), stream),
        );
        if (empty) finish();
      case _httpBody:
        if (!opened.isCompleted) throw const FormatException();
        if (!_events) refreshTimeout();
        if (!_output.add(frame.data, frame.data.length)) {
          abort(const RelayException._('Relay response buffer full'));
        }
      case _streamEnd:
        finish();
      default:
        throw const FormatException();
    }
  }

  @override
  void endOutput(RelayException? error) {
    _body = null;
    _output.finish(error);
  }
}

final class _SocketExchange extends _Exchange<RelaySocket>
    implements RelaySocket {
  _SocketExchange(super.channel, Uint8List head) {
    channel.send(_Frame(_wsOpen, id, head));
  }

  late final _output = _Output<dynamic>(_sendClose);
  final _fragments = <int, BytesBuilder>{};
  final _pending = Queue<_Frame>();
  final _closed = Completer<void>();
  int _pendingBytes = 0;
  bool _closing = false;

  @override
  bool get isOpen => opened.isCompleted && !finished && !_closing;

  @override
  Stream<dynamic> get stream => _output.stream;

  @override
  void add(dynamic data) {
    if (!isOpen) throw const RelayException._('Relay socket closed');
    final int type;
    final Uint8List bytes;
    if (data is String) {
      type = _wsText;
      bytes = utf8.encode(data);
    } else if (data is List<int>) {
      type = _wsBinary;
      bytes = data is Uint8List ? data : Uint8List.fromList(data);
    } else {
      throw const RelayException._('Expected a text or binary relay message');
    }
    if (bytes.length > _maxMessage) {
      throw const RelayException._('Relay message too large');
    }
    if (_pendingBytes + bytes.length > _maxMessage || _pending.length >= 1024) {
      throw const RelayException._('Relay socket send buffer full');
    }
    final idle = _pending.isEmpty;
    _pendingBytes += bytes.length;
    var offset = 0;
    do {
      final end = min(offset + _maxPayload, bytes.length);
      _pending.add(
        _Frame(type, id, bytes.sublist(offset, end), end < bytes.length),
      );
      offset = end;
    } while (offset < bytes.length);
    if (idle) channel.send(_pending.first);
  }

  void sent() {
    _pendingBytes -= _pending.removeFirst().data.length;
    if (_pending.isNotEmpty) {
      channel.send(_pending.first);
    } else if (_closing) {
      _sendClose();
    }
  }

  @override
  void receive(_Frame frame) {
    switch (frame.type) {
      case _wsOpened:
        if (opened.isCompleted) return;
        _timer?.cancel();
        opened.complete(this);
      case _wsText:
      case _wsBinary:
        if (_closing) return;
        if (!isOpen) throw const FormatException();
        var bytes = frame.data;
        if (frame.more || _fragments.containsKey(frame.type)) {
          final parts = _fragments.putIfAbsent(
            frame.type,
            () => BytesBuilder(copy: false),
          );
          if (parts.length + bytes.length > _maxMessage) {
            abort(const RelayException._('Relay message too large'));
            return;
          }
          parts.add(bytes);
          if (frame.more) return;
          _fragments.remove(frame.type);
          bytes = parts.takeBytes();
        }
        final data = frame.type == _wsText ? utf8.decode(bytes) : bytes;
        if (!_output.add(data, bytes.length)) {
          abort(const RelayException._('Relay socket buffer full'));
        }
      case _wsClose:
        final close = jsonDecode(utf8.decode(frame.data)) as Map;
        final code = close['code'] as int;
        finish(
          code == 1000 || code == 1001
              ? null
              : RelayException._('Relay socket closed', code: code),
        );
      default:
        throw const FormatException();
    }
  }

  void _sendClose() {
    if (finished) return;
    channel.send(
      _Frame(_wsClose, id, _jsonBytes({'code': 1000, 'reason': ''})),
    );
    finish();
  }

  @override
  Future<void> close() {
    if (isOpen) {
      _closing = true;
      // Explicit close drains submitted messages. Cancelling the subscription
      // instead drops unsent fragments and releases the remote socket at once.
      if (_pending.isEmpty) {
        _sendClose();
      } else {
        refreshTimeout();
      }
    }
    return _closed.future;
  }

  @override
  void endOutput(RelayException? error) {
    _fragments.clear();
    _pending.clear();
    _output.finish(error);
    _closed.complete();
  }
}
